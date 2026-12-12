class_name StoryPanel
extends OverlayPanel
## Story mode chapter list, opened from the main menu: every chapter of the
## book with its state (finished, available, locked) from [StoryProfile].
## The prologue goes through character creation first (the protagonist's
## name and look come from there); a later chapter starts again with what it
## began with the first time ([method StoryProfile.start_of]).

## Opacity of locked chapters (state is also written, never colour alone).
const LOCKED_ALPHA := 0.55

var _first_play: Button
var _list: ScrollContainer


func _ready() -> void:
	title_key = "story_menu_title"
	super._ready()


func _build_content() -> void:
	UIUtil.clear_children(body)
	var profile := StoryProfile.load_profile()
	var endings: Dictionary = profile.get("endings", {})
	body.add_child(UITheme.label(Data.t("story_menu_intro"), &"DimLabel", true))
	body.add_child(UITheme.label(Data.t("story_menu_endings", [int(endings.get("good", 0)), int(endings.get("bad", 0))]), &"SmallLabel"))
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
	var open := StoryProfile.unlocked()
	var done: Array = profile.get("done", [])
	var first: Button = null
	for id: Variant in StoryData.chapter_ids():
		var b := _entry(str(id), str(id) in open, str(id) in done, vb)
		if first == null and b != null:
			first = b
	_first_play = first
	_list = sc


## Opens on the first playable chapter, with the list at the top.
func _focus_first() -> void:
	if is_instance_valid(_first_play):
		_first_play.grab_focus()
	else:
		super._focus_first()
	if is_instance_valid(_list):
		_list.scroll_vertical = 0


## One chapter card; returns its play button (null when locked).
func _entry(id: String, is_open: bool, is_done: bool, parent: Container) -> Button:
	var ch := StoryData.chapter(id)
	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	card.modulate.a = 1.0 if is_open else LOCKED_ALPHA
	parent.add_child(card)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 14)
	card.add_child(hb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 2)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var title := Label.new()
	title.text = Data.t(str(ch.get("title", id)))
	vb.add_child(title)
	if ch.has("subtitle"):
		vb.add_child(UITheme.label(Data.t(str(ch["subtitle"])), &"DimLabel", true))
	var state := "story_menu_done" if is_done else ("story_menu_open" if is_open else "story_menu_locked")
	vb.add_child(UITheme.label(Data.t(state), &"SmallLabel"))
	if not is_open:
		return null
	var b := UITheme.button("story_menu_replay" if is_done else "story_menu_play", play.bind(id))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(b)
	return b


## Starts chapter [param id] (public so tests can press it).
func play(id: String) -> void:
	var carry := StoryProfile.start_of(id)
	Router.pending_world = {"mode": "story", "chapter": id, "carry": carry}
	if carry.has("survivor"):
		Router.pending_character = {}
		Router.start_new_game()
	else:
		# The prologue (or a chapter with nothing remembered) begins by
		# making the protagonist.
		Router.go("character")
