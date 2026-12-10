class_name NpcPanel
extends RefCounted
## Content of the survivor window ([GameWindows] "npc"): a trade tab where
## the player picks what to give and what to take, and a mission tab.
## Holds only what the player has picked; every change goes through
## [NpcSystem].
##
## Trade tab: left-click an item to add one unit, right-click to add the
## whole stack; click a picked item below to put it back.

const ROW_H := 28.0
const ICON_PX := 22.0

## Id of the survivor being talked to.
var npc_id := ""
var tab := "trade"
## Picked lines, [code]{"it": instance, "n": units}[/code].
var give: Array = []
var take: Array = []

var _w: GameWindows


## Starts a conversation with survivor [param id] (clears the picks).
func start(id: String) -> void:
	npc_id = id
	give.clear()
	take.clear()


func _npc() -> Dictionary:
	return _w.game.npcs.get_npc(npc_id) if _w != null else {}


## Cheap hash of what the panel shows (see [method GameWindows._signature]).
func signature(w: GameWindows) -> int:
	_w = w
	var n := _npc()
	if n.is_empty():
		return 0
	var parts: Array = [npc_id, tab, n["mission"].hash(), int(w.game.survivor.stats.get("kills", 0)), (n["stock"] as Array).size()]
	for l: Dictionary in give + take:
		parts.append(str((l["it"] as Dictionary).get("id", "")) + ":" + str(l["n"]))
	for it: Dictionary in n["stock"]:
		parts.append(int(it.get("n", 1)))
	for it: Dictionary in w.game.npcs.player_goods():
		parts.append(str(it["id"]) + ":" + str(it.get("n", 1)))
	return parts.hash()


func build(w: GameWindows, body: Control) -> void:
	_w = w
	var n := _npc()
	if n.is_empty():
		return
	_prune()
	var head := w._vbox(2)
	body.add_child(head)
	head.add_child(w._label("%s · %s" % [NpcSystem.role_name(n), Data.t("npc_zone_%d" % int(n["zone"]))], &"AccentLabel"))
	var hello := w._label("“%s”" % Data.t("npc_hello_" + str(n["role"])), &"DimLabel", true)
	hello.custom_minimum_size.x = 760.0
	head.add_child(hello)
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	for t: String in ["trade", "mission"]:
		tabs.add_child(w._button(Data.t("npc_tab_" + t), func() -> void:
			tab = t
			w._rebuild("npc"), tab == t))
	if tab == "mission":
		_build_mission(body, n)
	else:
		_build_trade(body, n)


# --- Trade -----------------------------------------------------------------------

## Drops picks whose item is gone (used, dropped, sold) or got smaller.
func _prune() -> void:
	var goods := _w.game.npcs.player_goods()
	var stock: Array = _npc()["stock"]
	give = give.filter(func(l: Dictionary) -> bool:
		return goods.any(func(x: Dictionary) -> bool: return is_same(x, l["it"])) and int(l["n"]) <= int((l["it"] as Dictionary).get("n", 1)))
	take = take.filter(func(l: Dictionary) -> bool:
		return stock.any(func(x: Dictionary) -> bool: return is_same(x, l["it"])) and int(l["n"]) <= int((l["it"] as Dictionary).get("n", 1)))


func _picked(lines: Array, it: Dictionary) -> int:
	for l: Dictionary in lines:
		if is_same(l["it"], it):
			return int(l["n"])
	return 0


func _pick(lines: Array, it: Dictionary, all: bool) -> void:
	var have := int(it.get("n", 1))
	for l: Dictionary in lines:
		if is_same(l["it"], it):
			l["n"] = have if all else mini(int(l["n"]) + 1, have)
			_w._rebuild("npc")
			return
	lines.append({"it": it, "n": have if all else 1})
	_w._rebuild("npc")


func _build_trade(body: Control, n: Dictionary) -> void:
	var w := _w
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 12)
	body.add_child(cols)
	var goods := w.game.npcs.player_goods()
	cols.add_child(_column(Data.t("npc_yours"), goods, give, true))
	cols.add_child(_column(Data.t("npc_theirs", [str(n["name"]).split(" ")[0]]), n["stock"], take, false))
	body.add_child(w._label(Data.t("npc_how_to_pick"), &"SmallLabel", true))
	var sums := HBoxContainer.new()
	sums.add_theme_constant_override("separation", 12)
	body.add_child(sums)
	sums.add_child(_picked_box(Data.t("npc_give", [Trade.give_total(give)]), give))
	sums.add_child(_picked_box(Data.t("npc_take", [Trade.take_total(take)]), take))
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	body.add_child(bar)
	var fair := Trade.is_fair(give, take)
	var status := ""
	if give.is_empty() and take.is_empty():
		status = Data.t("npc_pick_something")
	elif fair and Trade.give_total(give) > Trade.take_total(take):
		status = Data.t("npc_fair_over", [Trade.give_total(give) - Trade.take_total(take)])
	elif fair:
		status = Data.t("npc_fair")
	else:
		status = Data.t("npc_short", [Trade.take_total(take) - Trade.give_total(give)])
	var sl := w._label(status, &"" if fair else &"DimLabel")
	if fair:
		sl.add_theme_color_override("font_color", UITheme.COL_GOOD)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sl)
	bar.add_child(w._button(Data.t("npc_clear"), func() -> void:
		give.clear()
		take.clear()
		w._rebuild("npc"), give.is_empty() and take.is_empty()))
	bar.add_child(w._button(Data.t("npc_do_trade"), func() -> void:
		if w.game.npcs.trade(n, give, take):
			w.game.message(Data.t("npc_traded", [str(n["name"])]), "info")
			give.clear()
			take.clear()
		w._rebuild("npc"), not fair))


func _column(title: String, items: Array, lines: Array, mine: bool) -> Control:
	var w := _w
	var v := w._vbox(2)
	v.custom_minimum_size.x = 380.0
	v.add_child(w._label(title, &"HeaderLabel"))
	var sc := w._scroll(Vector2(380.0, 220.0))
	v.add_child(sc)
	var list := w._vbox(1)
	sc.add_child(list)
	if items.is_empty():
		list.add_child(w._label(Data.t("npc_nothing_mine" if mine else "npc_nothing_theirs"), &"DimLabel", true))
	for it: Dictionary in items:
		var left := int(it.get("n", 1)) - _picked(lines, it)
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0.0, ROW_H)
		b.disabled = left <= 0
		b.tooltip_text = w._item_tooltip(it)
		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override("separation", 6)
		b.add_child(h)
		h.add_child(w._icon_rect(str(it["id"]), ICON_PX))
		if left <= 0:
			h.modulate.a = 0.35
		var name := w._label(Items.label(it).replace(" (%d)" % int(it.get("n", 1)), "") + ("  ×%d" % left if left > 1 else ""))
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.clip_text = true
		h.add_child(name)
		var unit := Trade.item_value(it, 1) * (float(Data.npcs["trade"].get("buy_rate", 0.6)) if mine else 1.0)
		h.add_child(w._label(Data.t("npc_each", [_fmt(unit)]), &"DimLabel"))
		b.pressed.connect(func() -> void:
			UIUtil.sfx("ui_click")
			_pick(lines, it, false))
		b.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
					and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT and left > 0:
				UIUtil.sfx("ui_click")
				_pick(lines, it, true))
		list.add_child(b)
	return v


func _picked_box(title: String, lines: Array) -> Control:
	var w := _w
	var v := w._vbox(2)
	v.custom_minimum_size = Vector2(380.0, 64.0)
	v.add_child(w._label(title, &"DimLabel"))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	v.add_child(flow)
	for l: Dictionary in lines:
		var it: Dictionary = l["it"]
		var b := w._button("%s ×%d" % [Data.item_name(str(it["id"])), int(l["n"])], func() -> void:
			lines.erase(l)
			w._rebuild("npc"))
		b.icon = Data.item_icon(str(it["id"]))
		b.expand_icon = false
		b.tooltip_text = Data.t("npc_put_back")
		flow.add_child(b)
	return v


static func _fmt(v: float) -> String:
	if v >= 10.0 or is_equal_approx(v, roundf(v)):
		return str(int(round(v)))
	return "%.1f" % v


# --- Mission ---------------------------------------------------------------------

func _build_mission(body: Control, n: Dictionary) -> void:
	var w := _w
	var npcs := w.game.npcs
	var m: Dictionary = n["mission"]
	var first := str(n["name"]).split(" ")[0]
	if m.is_empty():
		var wait := maxf(float(n.get("next_mission", 0.0)) - w.game.clock.hours, 0.0)
		body.add_child(w._label(Data.t("npc_no_mission", [first, int(ceil(wait))]), &"DimLabel", true))
	else:
		var st := npcs.mission_state(n)
		body.add_child(w._label(NpcMissions.describe(m), &"HeaderLabel", true))
		if bool(m.get("accepted", false)):
			body.add_child(w._label(Data.t("npc_progress", [NpcMissions.progress(m, st), int(m.get("n", 1))])))
		body.add_child(w._label(Data.t("npc_reward"), &"DimLabel"))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		body.add_child(flow)
		for it: Dictionary in m.get("reward", []):
			var chip := w._button("%s ×%d" % [Data.item_name(str(it["id"])), int(it.get("n", 1))], func() -> void:
				w.open_catalog(str(it["id"])))
			chip.icon = Data.item_icon(str(it["id"]))
			chip.tooltip_text = w._item_tooltip(it)
			flow.add_child(chip)
		var bar := HBoxContainer.new()
		bar.add_theme_constant_override("separation", 8)
		body.add_child(bar)
		if not bool(m.get("accepted", false)):
			bar.add_child(w._button(Data.t("npc_accept"), func() -> void:
				npcs.accept_mission(n)
				w._rebuild("npc")))
		else:
			var done := NpcMissions.is_done(m, st)
			bar.add_child(w._button(Data.t("npc_hand_in"), func() -> void:
				npcs.complete_mission(n)
				w._rebuild("npc"), not done))
			bar.add_child(w._button(Data.t("npc_abandon"), func() -> void:
				npcs.abandon_mission(n)
				w._rebuild("npc")))
			if not done:
				bar.add_child(w._label(Data.t("npc_come_back"), &"DimLabel"))
	body.add_child(w._label(Data.t("npc_done_count", [first, int(n.get("done", 0))]), &"SmallLabel"))
