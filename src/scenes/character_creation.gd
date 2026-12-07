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
const TOP_STYLES: Array[String] = ["tshirt", "longsleeve", "jacket", "coat", "none"]
const BOTTOM_STYLES: Array[String] = ["pants", "shorts"]
## Picker rows in display order: [appearance key, string key].
const PICKERS: Array = [
	["skin", "char.skin"], ["hair", "char.hair_style"], ["hair_color", "char.hair_color"],
	["beard", "char.beard"], ["top_style", "char.top_style"], ["top", "char.top_color"],
	["bottom_style", "char.bottom_style"], ["bottom", "char.bottom_color"], ["shoes", "char.shoes"],
]
const FIRST_NAMES: Array[String] = [
	"Ana", "Beatriz", "Camila", "Daniela", "Fernanda", "Gabriela", "Helena", "Juliana", "Larissa",
	"Luana", "Mariana", "Patrícia", "Raquel", "Simone", "Tatiane", "Vanessa", "Cláudia", "Rosângela",
	"Antônio", "Bruno", "Carlos", "Diego", "Eduardo", "Fábio", "Gustavo", "Henrique", "João",
	"Leandro", "Marcelo", "Natanael", "Otávio", "Paulo", "Rafael", "Sérgio", "Thiago", "Vinícius",
	"Wesley", "Zé Carlos",
]
const LAST_NAMES: Array[String] = [
	"Silva", "Santos", "Oliveira", "Souza", "Rodrigues", "Ferreira", "Alves", "Pereira", "Lima",
	"Gomes", "Costa", "Ribeiro", "Martins", "Carvalho", "Almeida", "Lopes", "Soares", "Fernandes",
	"Vieira", "Barbosa", "Rocha", "Dias", "Nascimento", "Andrade", "Moreira", "Nunes", "Mendes",
	"Araújo", "Cardoso", "Teixeira", "Cavalcanti", "Monteiro", "Pinheiro", "Moura", "Batista",
]

var _app: Dictionary = {}
## key -> palette index (-1 = custom colour, e.g. a profession uniform).
var _pick_index: Dictionary = {}
var _pick_value_labels: Dictionary = {}
var _pick_swatches: Dictionary = {}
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
	for row: Array in PICKERS:
		_pick_index[str(row[0])] = 0
	_sync_indices_from_app()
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
	_name_edit.text = name_text if name_text != "" else random_name(_rng)
	var prev_app: Variant = prev.get("appearance")
	if prev_app is Dictionary and not (prev_app as Dictionary).is_empty():
		var restored: Dictionary = Appearance.from_save(prev_app as Dictionary)
		for k: String in restored.keys():
			_app[k] = restored[k]
		_sync_indices_from_app()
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


## Random Brazilian "First Last" name.
static func random_name(rng: RandomNumberGenerator) -> String:
	return "%s %s" % [FIRST_NAMES[rng.randi() % FIRST_NAMES.size()], LAST_NAMES[rng.randi() % LAST_NAMES.size()]]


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
	panel.size_flags_stretch_ratio = 0.8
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
		_name_edit.text = random_name(_rng)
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

	# Pickers.
	var ps := ScrollContainer.new()
	ps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ps.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ps.follow_focus = true
	body.add_child(ps)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override(&"h_separation", 6)
	grid.add_theme_constant_override(&"v_separation", 6)
	ps.add_child(grid)
	for row: Array in PICKERS:
		var key := str(row[0])
		var l := Label.new()
		l.text = Data.t(str(row[1]))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.theme_type_variation = &"DimLabel"
		grid.add_child(l)
		var prev := Button.new()
		prev.text = "<"
		prev.theme_type_variation = &"ArrowButton"
		prev.pressed.connect(_step_picker.bind(key, -1))
		UIUtil.wire_sounds(prev)
		grid.add_child(prev)
		var val := HBoxContainer.new()
		val.custom_minimum_size = Vector2(118, 0)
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
	return panel


func _build_tabs() -> Control:
	_tabs = TabContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_stretch_ratio = 1.2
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

func _picker_values(key: String) -> Array:
	match key:
		"skin": return Appearance.SKIN_TONES
		"hair": return Appearance.HAIR_STYLES
		"hair_color": return Appearance.HAIR_COLORS
		"beard": return [false, true]
		"top_style": return TOP_STYLES
		"top": return Appearance.CLOTH_COLORS
		"bottom_style": return BOTTOM_STYLES
		"bottom": return Appearance.PANTS_COLORS
		"shoes": return Appearance.SHOE_COLORS
	return []


## Finds each current appearance value in its palette (-1 when custom).
func _sync_indices_from_app() -> void:
	for row: Array in PICKERS:
		var key := str(row[0])
		var vals := _picker_values(key)
		var cur: Variant = _app.get(key)
		var idx := -1
		for i in vals.size():
			var v: Variant = vals[i]
			if v is Color and cur is Color:
				if (v as Color).is_equal_approx(cur as Color):
					idx = i
					break
			elif typeof(v) == typeof(cur) and v == cur:
				idx = i
				break
		_pick_index[key] = idx


func _step_picker(key: String, delta: int) -> void:
	var vals := _picker_values(key)
	if vals.is_empty():
		return
	var idx: int = int(_pick_index.get(key, 0))
	if idx < 0:
		idx = 0 if delta > 0 else vals.size() - 1
	else:
		idx = posmod(idx + delta, vals.size())
	_pick_index[key] = idx
	_app[key] = vals[idx]
	_refresh_pickers()


func _randomize_appearance() -> void:
	for row: Array in PICKERS:
		var key := str(row[0])
		var vals := _picker_values(key)
		if vals.is_empty():
			continue
		var idx := _rng.randi() % vals.size()
		_pick_index[key] = idx
		_app[key] = vals[idx]
	_refresh_pickers()


func _refresh_pickers() -> void:
	for row: Array in PICKERS:
		var key := str(row[0])
		var vl: Label = _pick_value_labels.get(key)
		var sw: PanelContainer = _pick_swatches.get(key)
		if vl == null or sw == null:
			continue
		var idx: int = int(_pick_index.get(key, 0))
		var vals := _picker_values(key)
		var cur: Variant = _app.get(key)
		sw.visible = cur is Color
		if cur is Color:
			UITheme.set_swatch_color(sw, cur as Color)
			vl.text = Data.t("char.uniform") if idx < 0 else "%d / %d" % [idx + 1, vals.size()]
		elif key == "beard":
			vl.text = Data.t("common.yes" if bool(cur) else "common.no")
		elif key == "hair":
			vl.text = Data.t("char.hair_" + str(cur))
		elif key == "top_style":
			vl.text = Data.t("char.top_" + str(cur))
		elif key == "bottom_style":
			vl.text = Data.t("char.bottom_" + str(cur))
		else:
			vl.text = str(cur)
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
		var clothing: Dictionary = p.get("clothing", {})
		for k: String in ["top", "bottom"]:
			var hex := str(clothing.get(k, ""))
			if hex != "" and Color.html_is_valid(hex):
				_app[k] = Color.html(hex)
		_sync_indices_from_app()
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
	Router.go("new_game")


func _unhandled_input(event: InputEvent) -> void:
	if UIUtil.is_back_event(event):
		get_viewport().set_input_as_handled()
		UIUtil.sfx(UIUtil.SFX_BACK)
		_on_back()
