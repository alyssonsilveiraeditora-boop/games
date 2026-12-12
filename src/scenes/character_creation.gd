extends Control
## Character creation: name, appearance (palette pickers with a live rotating
## [CharacterSprite] preview), profession and traits with a point budget.
##
## Points: budget = profession.points; positive traits cost points, negative
## traits give points. The remaining budget may never be pushed below 0 by a
## trait choice; a profession with a negative budget (e.g. doctor -2) must be
## balanced with negative traits before Start is enabled. Traits granted by the
## profession are shown checked and locked (Survivor.create applies them).
## Exclusive traits are treated symmetrically.
##
## Dev/test hooks: --ui-prof=<id>, --ui-tab=<n>, --shot=<png>.

## Seconds between preview rotation steps.
const ROTATE_STEP := 0.6
## Preview sprite scale.
const PREVIEW_SCALE := 3.0
## Max characters in the survivor's name.
const NAME_MAX := 24
## Look rows per tab: [tab string key, row keys]. Row keys: a look key
## ("sex", "skin", "hair"...), "wear:<slot>" (what is worn) or
## "color:<slot>" (its colour set, or its main colour when the slot has a
## free palette) or "color2:<slot>" (second colour from that palette, e.g.
## the sole of a shoe). See [Wardrobe].
const LOOK_TABS: Array = [
	["char.tab_body", ["sex", "skin", "hair", "hair_color", "beard", "beard_color", "underwear"]],
	["char.tab_clothes", ["wear:torso", "color:torso", "wear:torso_outer", "color:torso_outer", "wear:legs",
		"color:legs", "wear:feet", "color:feet", "color2:feet", "wear:hands", "color:hands"]],
	["char.tab_accessories", ["wear:head", "color:head", "wear:eyes", "color:eyes", "wear:face", "color:face",
		"wear:neck", "color:neck", "wear:necklace", "color:necklace", "wear:vest", "color:vest", "wear:belt",
		"color:belt", "wear:ears", "color:ears", "wear:arm_upper", "color:arm_upper", "wear:arm_lower",
		"color:arm_lower"]],
]
const SEXES: Array[String] = ["m", "f"]
const FIRST_NAMES: Array[String] = [
	"Ana", "Beatriz", "Camila", "Daniela", "Fernanda", "Gabriela", "Helena", "Juliana", "Larissa",
	"Luana", "Mariana", "Patrícia", "Raquel", "Simone", "Tatiane", "Vanessa", "Cláudia", "Rosângela",
	# --- names after this index are male (see FEMALE_NAMES)
	"Antônio", "Bruno", "Carlos", "Diego", "Eduardo", "Fábio", "Gustavo", "Henrique", "João",
	"Leandro", "Marcelo", "Natanael", "Otávio", "Paulo", "Rafael", "Sérgio", "Thiago", "Vinícius",
	"Wesley", "Zé Carlos",
]
## The first FEMALE_NAMES entries of FIRST_NAMES are female names.
const FEMALE_NAMES := 18
const LAST_NAMES: Array[String] = [
	"Silva", "Santos", "Oliveira", "Souza", "Rodrigues", "Ferreira", "Alves", "Pereira", "Lima",
	"Gomes", "Costa", "Ribeiro", "Martins", "Carvalho", "Almeida", "Lopes", "Soares", "Fernandes",
	"Vieira", "Barbosa", "Rocha", "Dias", "Nascimento", "Andrade", "Moreira", "Nunes", "Mendes",
	"Araújo", "Cardoso", "Teixeira", "Cavalcanti", "Monteiro", "Pinheiro", "Moura", "Batista",
]

var _app: Dictionary = {}
var _pick_value_labels: Dictionary = {}
var _pick_swatches: Dictionary = {}
var _look_tabs: TabContainer
var _profession := ""
var _selected_traits: Array[String] = []
var _trait_boxes: Dictionary = {}

var _name_edit: LineEdit
var _sprite: CharacterSprite
var _stage: Control
var _dir := 2
var _rot_t := 0.0
var _auto_rotate := true
var _prof_list: ItemList
var _prof_ids: Array[String] = []
var _prof_detail: VBoxContainer
var _points_label: Label
var _trait_msg: Label
var _summary: Label
var _start_btn: Button
var _tabs: TabContainer
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rng.randomize()
	_app = Appearance.default_survivor()
	var bg := MenuBackdrop.new()
	bg.dim = 0.6
	bg.fog_density = 0.25
	add_child(bg)
	_build()
	_auto_rotate = not UIUtil.reduce_motion()
	_restore_or_default()
	var hook_prof := UIUtil.cmd_arg("ui-prof")
	if hook_prof != "" and Data.professions_by_id.has(hook_prof):
		_select_profession(hook_prof, true)
	var hook_tab := UIUtil.cmd_arg("ui-tab")
	if hook_tab != "":
		_tabs.current_tab = clampi(int(hook_tab), 0, _tabs.get_tab_count() - 1)
	_name_edit.grab_focus.call_deferred()
	UIUtil.maybe_screenshot(self)


func _restore_or_default() -> void:
	var prev: Dictionary = Router.pending_character
	var name_text := str(prev.get("name", ""))
	_name_edit.text = name_text if name_text != "" else random_name(_rng, _sex())
	var prev_app: Variant = prev.get("appearance")
	if prev_app is Dictionary and not (prev_app as Dictionary).is_empty():
		_app = Appearance.from_save(prev_app as Dictionary)
	var prof := str(prev.get("profession", ""))
	if not Data.professions_by_id.has(prof):
		prof = "unemployed" if Data.professions_by_id.has("unemployed") else ""
		if prof == "" and not _prof_ids.is_empty():
			prof = _prof_ids[0]
	# Keep restored clothes when coming back; apply the uniform otherwise.
	_select_profession(prof, not (prev_app is Dictionary))
	var prev_traits: Array = prev.get("traits", [])
	for t: Variant in prev_traits:
		var id := str(t)
		if Data.traits_by_id.has(id) and not id in _selected_traits and _can_add(id) == "":
			_selected_traits.append(id)
	_refresh_traits()
	_refresh_pickers()


## Random Brazilian "First Last" name; [param sex] "f" or "m" picks the first
## name from that half of the list ("" = any).
static func random_name(rng: RandomNumberGenerator, sex: String = "") -> String:
	var lo := 0
	var hi := FIRST_NAMES.size()
	if sex == "f":
		hi = FEMALE_NAMES
	elif sex == "m":
		lo = FEMALE_NAMES
	return "%s %s" % [FIRST_NAMES[lo + rng.randi() % (hi - lo)], LAST_NAMES[rng.randi() % LAST_NAMES.size()]]


# --- Layout ---------------------------------------------------------------------------

func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 40)
	for side: String in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 28)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override(&"separation", 14)
	margin.add_child(root)
	var title := Label.new()
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override(&"font_size", UITheme.FONT_TITLE - 8)
	title.text = Data.t("char.title")
	root.add_child(title)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override(&"separation", 18)
	root.add_child(cols)
	cols.add_child(_build_identity())
	cols.add_child(_build_tabs())

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 16)
	root.add_child(footer)
	var back := UITheme.button("common.back", _on_back, UIUtil.SFX_BACK)
	back.custom_minimum_size = Vector2(150, 0)
	footer.add_child(back)
	_summary = UITheme.label("", &"DimLabel")
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(_summary)
	_start_btn = UITheme.button("char.start", _on_start, UIUtil.SFX_CONFIRM)
	_start_btn.theme_type_variation = &"DangerButton"
	_start_btn.custom_minimum_size = Vector2(200, 0)
	footer.add_child(_start_btn)


func _build_identity() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.25
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 10)
	panel.add_child(vb)
	vb.add_child(UITheme.header("char.identity"))

	var name_row := HBoxContainer.new()
	vb.add_child(name_row)
	var nl := Label.new()
	nl.text = Data.t("char.name")
	name_row.add_child(nl)
	_name_edit = LineEdit.new()
	_name_edit.max_length = NAME_MAX
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.placeholder_text = Data.t("char.name_placeholder")
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh_summary())
	name_row.add_child(_name_edit)
	var dice := UITheme.button("char.random_name", func() -> void:
		_name_edit.text = random_name(_rng, _sex())
		_refresh_summary())
	name_row.add_child(dice)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 14)
	vb.add_child(body)

	# Preview.
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override(&"separation", 6)
	body.add_child(pv)
	var inset := PanelContainer.new()
	inset.theme_type_variation = &"InsetPanel"
	inset.custom_minimum_size = Vector2(176, 236)
	inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_child(inset)
	_stage = Control.new()
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(_stage)
	_sprite = CharacterSprite.new()
	_sprite.scale = Vector2(PREVIEW_SCALE, PREVIEW_SCALE)
	_stage.add_child(_sprite)
	_stage.resized.connect(_place_sprite)
	var rot := HBoxContainer.new()
	rot.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_child(rot)
	var rl := Button.new()
	rl.text = "<"
	rl.theme_type_variation = &"ArrowButton"
	rl.tooltip_text = Data.t("char.rotate")
	rl.pressed.connect(func() -> void: _rotate(-1))
	UIUtil.wire_sounds(rl)
	rot.add_child(rl)
	var rr := Button.new()
	rr.text = ">"
	rr.theme_type_variation = &"ArrowButton"
	rr.tooltip_text = Data.t("char.rotate")
	rr.pressed.connect(func() -> void: _rotate(1))
	UIUtil.wire_sounds(rr)
	rot.add_child(rr)
	var rnd := UITheme.button("char.random_look", _randomize_appearance)
	pv.add_child(rnd)

	# Look pickers, one tab per group, and ready-made styles.
	_look_tabs = TabContainer.new()
	_look_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_look_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_look_tabs.tab_changed.connect(func(_i: int) -> void: UIUtil.sfx(UIUtil.SFX_CLICK))
	body.add_child(_look_tabs)
	for tab: Array in LOOK_TABS:
		var ps := ScrollContainer.new()
		ps.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		ps.follow_focus = true
		_look_tabs.add_child(ps)
		_look_tabs.set_tab_title(_look_tabs.get_tab_count() - 1, Data.t(str(tab[0])))
		var grid := GridContainer.new()
		grid.columns = 4
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override(&"h_separation", 6)
		grid.add_theme_constant_override(&"v_separation", 4)
		ps.add_child(grid)
		for key: String in tab[1]:
			_add_picker_row(grid, key)
	_look_tabs.add_child(_build_styles())
	_look_tabs.set_tab_title(_look_tabs.get_tab_count() - 1, Data.t("char.tab_styles"))
	return panel


func _add_picker_row(grid: GridContainer, key: String) -> void:
	var l := Label.new()
	l.text = _row_label(key)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.theme_type_variation = &"SmallLabel" if key.begins_with("color") else &"DimLabel"
	grid.add_child(l)
	var prev := Button.new()
	prev.text = "<"
	prev.theme_type_variation = &"ArrowButton"
	prev.pressed.connect(_step_picker.bind(key, -1))
	UIUtil.wire_sounds(prev)
	grid.add_child(prev)
	var val := HBoxContainer.new()
	val.custom_minimum_size = Vector2(150, 0)
	val.add_theme_constant_override(&"separation", 6)
	var sw := UITheme.swatch(Color.BLACK, 14)
	val.add_child(sw)
	var vl := Label.new()
	vl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.add_child(vl)
	grid.add_child(val)
	var nxt := Button.new()
	nxt.text = ">"
	nxt.theme_type_variation = &"ArrowButton"
	nxt.pressed.connect(_step_picker.bind(key, 1))
	UIUtil.wire_sounds(nxt)
	grid.add_child(nxt)
	_pick_value_labels[key] = vl
	_pick_swatches[key] = sw


## The "Estilos" tab: the profession's uniform and the ready-made outfits.
func _build_styles() -> Control:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	sc.add_child(vb)
	vb.add_child(UITheme.label(Data.t("char.styles_hint"), &"SmallLabel", true))
	var uni := Button.new()
	uni.text = Data.t("char.styles_uniform")
	uni.pressed.connect(func() -> void: apply_wear(Appearance.profession_wear(_profession, _sex())))
	UIUtil.wire_sounds(uni)
	vb.add_child(uni)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(grid)
	for p: Dictionary in Data.wardrobe.get("presets", []):
		var b := Button.new()
		b.text = Data.l(p.get("name", ""))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(p.get("id", ""))
		b.pressed.connect(func() -> void: apply_wear(Appearance.preset_wear(id, _sex())))
		UIUtil.wire_sounds(b)
		grid.add_child(b)
	return sc


func _build_tabs() -> Control:
	_tabs = TabContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_stretch_ratio = 1.0
	_tabs.tab_changed.connect(func(_i: int) -> void: UIUtil.sfx(UIUtil.SFX_CLICK))

	# Profession tab.
	var prof := HBoxContainer.new()
	prof.add_theme_constant_override(&"separation", 16)
	_tabs.add_child(prof)
	_tabs.set_tab_title(0, Data.t("char.profession"))
	_prof_list = ItemList.new()
	_prof_list.custom_minimum_size = Vector2(200, 0)
	_prof_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_prof_ids.clear()
	for p: Variant in Data.professions:
		if p is Dictionary:
			var pd: Dictionary = p
			var id := str(pd.get("id", ""))
			_prof_ids.append(id)
			var idx := _prof_list.add_item(Data.l(pd.get("name", id)))
			_prof_list.set_item_tooltip(idx, Data.l(pd.get("desc", "")))
	_prof_list.item_selected.connect(func(i: int) -> void:
		UIUtil.sfx(UIUtil.SFX_CLICK)
		_select_profession(_prof_ids[i], true))
	prof.add_child(_prof_list)
	var ds := ScrollContainer.new()
	ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ds.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	prof.add_child(ds)
	_prof_detail = VBoxContainer.new()
	_prof_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prof_detail.add_theme_constant_override(&"separation", 8)
	ds.add_child(_prof_detail)
	if _prof_ids.is_empty():
		_prof_detail.add_child(UITheme.label(Data.t("char.no_professions"), &"DimLabel", true))

	# Traits tab.
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override(&"separation", 8)
	_tabs.add_child(tv)
	_tabs.set_tab_title(1, Data.t("char.traits"))
	_points_label = Label.new()
	_points_label.theme_type_variation = &"HeaderLabel"
	_points_label.add_theme_font_size_override(&"font_size", UITheme.FONT_BASE + 2)
	tv.add_child(_points_label)
	_trait_msg = UITheme.label("", &"SmallLabel", true)
	tv.add_child(_trait_msg)
	var lists := HBoxContainer.new()
	lists.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lists.add_theme_constant_override(&"separation", 16)
	tv.add_child(lists)
	lists.add_child(_trait_column("char.traits_positive", true))
	lists.add_child(_trait_column("char.traits_negative", false))
	return _tabs


func _trait_column(header_key: String, positive: bool) -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override(&"separation", 6)
	var h := Label.new()
	h.text = Data.t(header_key)
	h.theme_type_variation = &"DimLabel"
	h.uppercase = true
	col.add_child(h)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	col.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 0)
	sc.add_child(list)
	var entries: Array = []
	for t: Variant in Data.traits:
		if t is Dictionary and (int((t as Dictionary).get("cost", 0)) > 0) == positive:
			entries.append(t)
	if entries.is_empty():
		list.add_child(UITheme.label(Data.t("char.no_traits"), &"SmallLabel", true))
	for t: Dictionary in entries:
		var id := str(t.get("id", ""))
		var cost := int(t.get("cost", 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 4)
		var cb := CheckBox.new()
		cb.text = Data.l(t.get("name", id))
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		cb.tooltip_text = _trait_tooltip(t)
		cb.toggled.connect(_on_trait_toggled.bind(id, cb))
		UIUtil.wire_sounds(cb, "")
		row.add_child(cb)
		var cl := Label.new()
		# Points delta for the player: positive traits spend, negative give.
		cl.text = ("%+d" % -cost)
		cl.theme_type_variation = &"SmallLabel"
		cl.custom_minimum_size = Vector2(30, 0)
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(cl)
		list.add_child(row)
		_trait_boxes[id] = cb
	return col


func _trait_tooltip(t: Dictionary) -> String:
	var lines: PackedStringArray = [Data.l(t.get("desc", ""))]
	var cost := int(t.get("cost", 0))
	lines.append(Data.t("char.trait_cost" if cost > 0 else "char.trait_gain", [absi(cost)]))
	var ex: Array = _exclusive_of(str(t.get("id", "")))
	if not ex.is_empty():
		var names: PackedStringArray = []
		for e: String in ex:
			names.append(Data.l((Data.traits_by_id.get(e, {}) as Dictionary).get("name", e)))
		lines.append(Data.t("char.trait_exclusive", [", ".join(names)]))
	return "\n".join(lines)


# --- Appearance -------------------------------------------------------------------------

func _sex() -> String:
	return str(_app.get("sex", "m"))


func _wear() -> Dictionary:
	if not _app.get("wear") is Dictionary:
		_app["wear"] = {}
	return _app["wear"]


## The wear slot of a "color:" or "color2:" row.
func _color_slot(key: String) -> String:
	return key.substr(key.find(":") + 1)


## Colour [param i] of a wear entry's colours as a Color (null if unset).
func _palette_color(cols: Array, i: int) -> Variant:
	if cols.size() <= i or not cols[i] is String or str(cols[i]) in ["", "none"]:
		return null
	return Color.html(str(cols[i]))


func _row_label(key: String) -> String:
	if key.begins_with("wear:"):
		return Data.t("char.slot_" + key.substr(5))
	if key.begins_with("color:"):
		return Data.t("char.color")
	if key.begins_with("color2:"):
		return Data.t("char.color_sole")
	return Data.t("char." + key)


## Values a row steps through.
func _row_values(key: String) -> Array:
	if key.begins_with("wear:"):
		var out: Array = [""]
		out.append_array(Wardrobe.choices(key.substr(5)))
		return out
	if key.begins_with("color:") or key.begins_with("color2:"):
		var slot := _color_slot(key)
		var e: Dictionary = _wear().get(slot, {})
		if e.is_empty():
			return []
		var pal := Wardrobe.palette(slot)
		if pal.is_empty():
			return Wardrobe.variants(str(e.get("g", ""))) if key.begins_with("color:") else []
		var out2: Array = []
		for h: Variant in pal.get("main" if key.begins_with("color:") else "second", []):
			out2.append(Color.html(str(h)))
		return out2
	match key:
		"sex": return SEXES
		"skin": return Appearance.SKIN_TONES
		"hair": return Wardrobe.hair_styles()
		"hair_color", "beard_color": return Appearance.HAIR_COLORS
		"beard": return Wardrobe.beard_styles()
		"underwear": return Appearance.UNDERWEAR_COLORS
	return []


## Index of the current value in [method _row_values] (-1 = not in the list).
func _row_index(key: String) -> int:
	var vals := _row_values(key)
	var cur: Variant
	if key.begins_with("wear:"):
		cur = str((_wear().get(key.substr(5), {}) as Dictionary).get("g", ""))
	elif key.begins_with("color:") or key.begins_with("color2:"):
		cur = (_wear().get(_color_slot(key), {}) as Dictionary).get("c", [])
		if not Wardrobe.palette(_color_slot(key)).is_empty():
			cur = _palette_color(cur as Array, 0 if key.begins_with("color:") else 1)
	else:
		cur = _app.get(key)
	for i in vals.size():
		var v: Variant = vals[i]
		if v is Color and cur is Color:
			if (v as Color).is_equal_approx(cur as Color):
				return i
		elif typeof(v) == typeof(cur) and v == cur:
			return i
	return -1


## Sets row [param key] to value [param idx] of its list.
func set_row(key: String, idx: int) -> void:
	var vals := _row_values(key)
	if vals.is_empty():
		return
	idx = posmod(idx, vals.size())
	if key.begins_with("wear:"):
		var slot := key.substr(5)
		var id := str(vals[idx])
		if id == "":
			_wear().erase(slot)
		else:
			var old: Dictionary = _wear().get(slot, {})
			_wear()[slot] = Wardrobe.entry(id, 0)
			# A free-colour slot keeps the colours picked so far when the
			# model changes (red sneakers become red high-tops).
			if not Wardrobe.palette(slot).is_empty() and (old.get("c", []) as Array).size() >= 2:
				_wear()[slot]["c"] = (old["c"] as Array).duplicate()
	elif key.begins_with("color:") or key.begins_with("color2:"):
		var slot2 := _color_slot(key)
		var e: Dictionary = _wear()[slot2]
		if vals[idx] is Color:
			var cols: Array = (e.get("c", []) as Array).duplicate()
			while cols.size() < 2:
				cols.append("none")
			cols[0 if key.begins_with("color:") else 1] = "#" + (vals[idx] as Color).to_html(false)
			e["c"] = cols
		else:
			e["c"] = (vals[idx] as Array).duplicate()
	else:
		_app[key] = vals[idx]


func _step_picker(key: String, delta: int) -> void:
	var vals := _row_values(key)
	if vals.is_empty():
		return
	var idx := _row_index(key)
	if idx < 0:
		idx = 0 if delta > 0 else vals.size() - 1
	else:
		idx += delta
	set_row(key, idx)
	_refresh_pickers()


## Replaces what is worn with [param wear] (a profession uniform or a style).
func apply_wear(wear: Dictionary) -> void:
	_app["wear"] = wear.duplicate(true)
	_refresh_pickers()


func _randomize_appearance() -> void:
	for key: String in ["skin", "hair", "hair_color", "underwear"]:
		set_row(key, _rng.randi())
	_app["beard_color"] = _app["hair_color"]
	_app["beard"] = "none"
	if _sex() == "m" and _rng.randf() < 0.55:
		set_row("beard", _rng.randi())
	var presets: Array = Data.wardrobe.get("presets", [])
	if not presets.is_empty():
		var p: Dictionary = presets[_rng.randi() % presets.size()]
		_app["wear"] = Appearance.preset_wear(str(p.get("id", "")), _sex())
		for slot: String in _wear().keys():
			set_row("color:" + slot, _rng.randi())
			if not Wardrobe.palette(slot).is_empty():
				set_row("color2:" + slot, _rng.randi())
	_refresh_pickers()


func _row_text(key: String, idx: int, cur: Variant) -> String:
	if key == "sex":
		return Data.t("char.sex_" + str(cur))
	if key == "hair":
		return Wardrobe.style_name("hair", str(cur))
	if key == "beard":
		return Wardrobe.style_name("beards", str(cur))
	if key.begins_with("wear:"):
		var id := str(cur)
		return Data.t("char.none") if id == "" else Data.l(Wardrobe.def(id).get("name", id))
	var n := _row_values(key).size()
	if n == 0:
		return "—"
	return Data.t("char.uniform") if idx < 0 else "%d / %d" % [idx + 1, n]


func _refresh_pickers() -> void:
	for key: String in _pick_value_labels.keys():
		var vl: Label = _pick_value_labels[key]
		var sw: PanelContainer = _pick_swatches[key]
		var idx := _row_index(key)
		var cur: Variant = null
		if key.begins_with("wear:"):
			cur = str((_wear().get(key.substr(5), {}) as Dictionary).get("g", ""))
		elif key.begins_with("color:") or key.begins_with("color2:"):
			var cols: Array = (_wear().get(_color_slot(key), {}) as Dictionary).get("c", [])
			cur = _palette_color(cols, 0 if key.begins_with("color:") else 1)
		else:
			cur = _app.get(key)
		sw.visible = cur is Color
		if cur is Color:
			UITheme.set_swatch_color(sw, cur as Color)
		vl.text = _row_text(key, idx, cur)
	_sprite.set_appearance(_app)
	_sprite.play("walk" if _auto_rotate else "idle", _dir)


func _place_sprite() -> void:
	_sprite.position = Vector2(_stage.size.x * 0.5, _stage.size.y - 14.0)


func _rotate(step: int) -> void:
	_dir = posmod(_dir + step, 8)
	_rot_t = 0.0
	_sprite.play(_sprite.anim, _dir)


func _process(delta: float) -> void:
	if not is_instance_valid(_sprite):
		return
	if _auto_rotate:
		_rot_t += delta
		if _rot_t >= ROTATE_STEP:
			_rot_t -= ROTATE_STEP
			_dir = (_dir + 1) % 8
			_sprite.play(_sprite.anim, _dir)
	_sprite.tick(delta)


# --- Profession ------------------------------------------------------------------------

func _select_profession(id: String, apply_uniform: bool) -> void:
	_profession = id
	var idx := _prof_ids.find(id)
	if idx >= 0:
		_prof_list.select(idx)
		_prof_list.ensure_current_is_visible()
	var p: Dictionary = Data.professions_by_id.get(id, {})
	if apply_uniform:
		_app["wear"] = Appearance.profession_wear(id, _sex())
	# Drop chosen traits that are granted by, or conflict with, the new profession.
	var granted := _granted_traits()
	var kept: Array[String] = []
	for t: String in _selected_traits:
		if not t in granted and not _conflicts_with_any(t, granted):
			kept.append(t)
	_selected_traits = kept
	_fill_profession_detail(p)
	_refresh_traits()
	_refresh_pickers()


func _fill_profession_detail(p: Dictionary) -> void:
	UIUtil.clear_children(_prof_detail)
	if p.is_empty():
		return
	var name_l := Label.new()
	name_l.theme_type_variation = &"HeaderLabel"
	name_l.text = Data.l(p.get("name", ""))
	_prof_detail.add_child(name_l)
	_prof_detail.add_child(UITheme.label(Data.l(p.get("desc", "")), &"", true))
	_prof_detail.add_child(UITheme.rule())
	var skills: Dictionary = p.get("skills", {})
	var sk_parts: PackedStringArray = []
	for sk: String in skills.keys():
		sk_parts.append("%s %d" % [UIUtil.skill_name(sk), int(skills[sk])])
	_detail_line("char.start_skills", ", ".join(sk_parts) if not sk_parts.is_empty() else Data.t("common.none"))
	var xp: Dictionary = p.get("xp_mult", {})
	var xp_parts: PackedStringArray = []
	for sk: String in xp.keys():
		xp_parts.append("%s ×%s" % [UIUtil.skill_name(sk), UIUtil.fmt_num(float(xp[sk]), 2)])
	if not xp_parts.is_empty():
		_detail_line("char.xp_bonus", ", ".join(xp_parts))
	var items: Array = p.get("items", [])
	var it_parts: PackedStringArray = []
	for it: Variant in items:
		it_parts.append(Data.item_name(str(it)))
	_detail_line("char.start_items", ", ".join(it_parts) if not it_parts.is_empty() else Data.t("common.none"))
	var granted := _granted_traits()
	if not granted.is_empty():
		var tn: PackedStringArray = []
		for t: String in granted:
			tn.append(Data.l((Data.traits_by_id.get(t, {}) as Dictionary).get("name", t)))
		_detail_line("char.granted_traits", ", ".join(tn))
	var pts := int(p.get("points", 0))
	_detail_line("char.trait_points", "%+d" % pts)


func _detail_line(key: String, value: String) -> void:
	var l := UITheme.label(Data.t(key) + "  " + value, &"", true)
	_prof_detail.add_child(l)


# --- Traits ---------------------------------------------------------------------------------

func _granted_traits() -> Array[String]:
	var out: Array[String] = []
	var p: Dictionary = Data.professions_by_id.get(_profession, {})
	for t: Variant in p.get("traits", []):
		out.append(str(t))
	return out


## Every trait that excludes [param id] or is excluded by it.
func _exclusive_of(id: String) -> Array[String]:
	var out: Array[String] = []
	var t: Dictionary = Data.traits_by_id.get(id, {})
	for e: Variant in t.get("exclusive", []):
		out.append(str(e))
	for other: Variant in Data.traits:
		if other is Dictionary:
			var od: Dictionary = other
			var oid := str(od.get("id", ""))
			if id in (od.get("exclusive", []) as Array) and not oid in out:
				out.append(oid)
	return out


func _conflicts_with_any(id: String, others: Array[String]) -> bool:
	var ex := _exclusive_of(id)
	for o: String in others:
		if o in ex:
			return true
	return false


func _budget() -> int:
	return int((Data.professions_by_id.get(_profession, {}) as Dictionary).get("points", 0))


## Points left: budget minus the cost of every chosen trait.
func _remaining() -> int:
	var r := _budget()
	for t: String in _selected_traits:
		r -= int((Data.traits_by_id.get(t, {}) as Dictionary).get("cost", 0))
	return r


## "" when [param id] can be added, else the localized reason.
func _can_add(id: String) -> String:
	var granted := _granted_traits()
	if id in granted:
		return Data.t("char.err_granted")
	var all: Array[String] = granted.duplicate()
	all.append_array(_selected_traits)
	if _conflicts_with_any(id, all):
		return Data.t("char.err_exclusive")
	var cost := int((Data.traits_by_id.get(id, {}) as Dictionary).get("cost", 0))
	if cost > 0 and _remaining() - cost < 0:
		return Data.t("char.err_points")
	return ""


## "" when [param id] can be removed, else the localized reason.
func _can_remove(id: String) -> String:
	var cost := int((Data.traits_by_id.get(id, {}) as Dictionary).get("cost", 0))
	if cost < 0 and _remaining() + cost < 0:
		return Data.t("char.err_points")
	return ""


func _on_trait_toggled(on: bool, id: String, cb: CheckBox) -> void:
	var err := _can_add(id) if on else _can_remove(id)
	if err != "":
		cb.set_pressed_no_signal(not on)
		_trait_msg.text = err
		_trait_msg.theme_type_variation = &"WarnLabel"
		UIUtil.sfx(UIUtil.SFX_ERROR)
		return
	if on:
		_selected_traits.append(id)
	else:
		_selected_traits.erase(id)
	UIUtil.sfx(UIUtil.SFX_CLICK)
	_trait_msg.text = ""
	_refresh_traits()


func _refresh_traits() -> void:
	var granted := _granted_traits()
	var rem := _remaining()
	for id: String in _trait_boxes.keys():
		var cb: CheckBox = _trait_boxes[id]
		var is_granted := id in granted
		var is_on := is_granted or id in _selected_traits
		cb.set_pressed_no_signal(is_on)
		if is_granted:
			cb.disabled = true
		elif is_on:
			cb.disabled = _can_remove(id) != ""
		else:
			cb.disabled = _can_add(id) != ""
	_points_label.text = Data.t("char.points_left", [rem])
	_points_label.theme_type_variation = &"AccentLabel" if rem < 0 else &"HeaderLabel"
	if rem < 0:
		_trait_msg.text = Data.t("char.err_negative_budget")
		_trait_msg.theme_type_variation = &"WarnLabel"
	elif _trait_msg.theme_type_variation == &"SmallLabel" or _trait_msg.text == Data.t("char.err_negative_budget"):
		_trait_msg.text = Data.t("char.traits_hint")
		_trait_msg.theme_type_variation = &"SmallLabel"
	_start_btn.disabled = rem < 0
	_start_btn.tooltip_text = Data.t("char.err_negative_budget") if rem < 0 else ""
	_refresh_summary()


func _refresh_summary() -> void:
	if not is_instance_valid(_summary):
		return
	_summary.text = Data.t("char.summary", [UIUtil.profession_name(_profession), _selected_traits.size(), _remaining()])


# --- Navigation ------------------------------------------------------------------------------

func _on_start() -> void:
	if _remaining() < 0:
		UIUtil.sfx(UIUtil.SFX_ERROR)
		_tabs.current_tab = 1
		return
	var n := _name_edit.text.strip_edges()
	if n == "":
		n = random_name(_rng)
	var traits: Array = []
	for t: String in _selected_traits:
		traits.append(t)
	Router.pending_character = {"name": n, "profession": _profession, "traits": traits,
		"appearance": Appearance.to_save(_app)}
	Router.start_new_game()


func _on_back() -> void:
	# Remember the draft so returning here restores it.
	var traits: Array = []
	for t: String in _selected_traits:
		traits.append(t)
	Router.pending_character = {"name": _name_edit.text.strip_edges(), "profession": _profession,
		"traits": traits, "appearance": Appearance.to_save(_app)}
	# The story mode comes here from the main menu, not from New Game.
	Router.go("menu" if str(Router.pending_world.get("mode", "")) == "story" else "new_game")


func _unhandled_input(event: InputEvent) -> void:
	if UIUtil.is_back_event(event):
		get_viewport().set_input_as_handled()
		UIUtil.sfx(UIUtil.SFX_BACK)
		_on_back()
