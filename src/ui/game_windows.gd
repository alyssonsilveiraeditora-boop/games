class_name GameWindows
extends CanvasLayer
## In-game windows: inventory + loot (drag & drop), health, skills, crafting,
## building, map and the "Memórias da Cidade" journal, plus the right-click
## context menu.
##
## The UI owns no game state: every change goes through the session's systems
## ([Survivor], [Interactions], [Crafting], [BuildSystem], [WorldData]).
## Windows rebuild only when a cheap signature of what they show changes, so
## hovering and dragging are never interrupted by a refresh.
##
## Usage (done by [GameSession]):
## [codeblock]
## windows = GameWindows.new()
## add_child(windows)
## windows.setup(self)
## windows.toggle("inventory")
## [/codeblock]

const NAMES := ["inventory", "health", "skills", "map", "build", "crafting", "journal", "catalog", "npc"]
## Windows that stop the character from walking while open.
## Windows that stop the character from walking while open (none: the map
## follows the player like a GPS while you walk).
const MOVE_BLOCKING: Array[String] = []
## Seconds between map texture refreshes while the map is open.
const MAP_TILE_REFRESH_S := 1.0
const ROW_H := 30.0
const ICON_PX := 26.0
const SLOT_PX := 42.0
const REFRESH_S := 0.25
## How far (tiles) the player may walk away before an opened container closes.
const LOOT_REACH := 1.9
## Wound treatments that need a target part.
const WOUND_ACTIONS := ["bandage", "adhesive_bandage", "rag_bandage", "disinfect", "splint", "suture", "tweezers", "first_aid_kit"]
const PILL_ACTIONS := ["painkiller", "antibiotic", "vitamins", "cold_meds", "charcoal", "antidepressant", "sleeping_pill"]
const HAND_SLOTS := ["primary", "secondary"]
const BANDAGE_DIRTY_H := 20.0
## Lowest height a list or scroll area shrinks to (see _fit_to_content).
const FIT_FLOOR := 90.0
## Width of the band along a window's border that resizes it (its padding).
const EDGE_GRAB := 12.0
## Size of the bottom-right corner that resizes both ways.
const CORNER_GRAB := 20.0
## Smallest map canvas once the player resizes the map window.
const MAP_MIN_RESIZED := Vector2(360.0, 220.0)

## Map colours by floor-name prefix (first match wins).
const MAP_BUILDING := Color("6b5a48")
const MAP_WALL := Color("231f1b")
const MAP_UNKNOWN := Color("0d0d0e")
const MAP_PLAYER := Color("d84a3a")
const MAP_SAFE := Color("62c47e")
const MAP_MILITARY := Color("d2a640")
const MAP_BAIRRO := Color("f08a4b")
const MAP_ORLA := Color("5ccbd8")
const MAP_MARK := Color("7fc8e8")
## Respawn bed, and the skull where the inventory was left on death.
const MAP_BED := Color("9be37a")
const MAP_DEATH := Color("ff6a5a")
const MAP_SKULL := Color("efe6d2")
## Colours by [enum WorldData.MapClass].
const MAP_CLASS_COLORS := [Color("34452c"), Color("3b3b3d"), Color("6a6862"), Color("6b5a48"), Color("231f1b"),
	Color("27384a"), Color("1f2e1d"), Color("4d4030"), Color("4a3826"), Color("5d5c58"), Color("7a6e52")]
const MAP_ZOOM_MIN := 0.25
const MAP_ZOOM_MAX := 8.0

var game: GameSession
var _root: Control
var _wins: Dictionary = {}
var _bodies: Dictionary = {}
var _titles: Dictionary = {}
var _order: Array = []
var _sig: Dictionary = {}
var _refresh_t := 0.0
var _drag_win: Control = null
var _drag_off := Vector2.ZERO
## Window being resized by an edge or corner, the edges held (-1, 0, 1 per
## axis) and its rect when the drag started.
var _size_win: String = ""
var _size_edges := Vector2i.ZERO
var _size_from := Rect2()
var _size_mouse := Vector2.ZERO
## Where the player put each window and how big they made it:
## name -> {"x", "y", "w", "h"} (w = 0: the window keeps its natural size).
## Kept in the settings file, so it survives closing the game.
var _layout: Dictionary = {}

var _ctx_blocker: Control
var _ctx: PanelContainer
var _ctx_box: VBoxContainer

# Inventory / loot pane state.
var _loot_cont: Dictionary = {}
var _loot_title := ""
var _loot_origin := Vector2.ZERO
var _has_container := false

# Other window state.
var _craft_filter := ""
var _craft_prop := ""
var _craft_sel := ""
var _craft_only_ok := false
var _build_sel := ""
var _health_part := ""
var _journal_sel := ""
var _journal_tab := "memories"
## Catalog: search text, category filter, item shown and the items visited before it.
var _cat_query := ""
var _cat_filter := ""
var _cat_sel := ""
var _cat_back: Array[String] = []
var _map_zoom := 1.0
## Survivor window state (trade picks, tab).
var _npc_ui := NpcPanel.new()
## Closes the survivor window when the player walks this far away.
const NPC_REACH := 3.5
var _map_center := Vector2.ZERO
## True while the map keeps the player centred (until the map is dragged).
var _map_follow := true
var _map_tiles_t := 0.0
## Vector2i sector -> [ImageTexture, explored signature]
var _map_tiles: Dictionary = {}
var _map_canvas: Control
## Military base sectors of this world (listed once per seed).
var _map_military: Array[Vector2i] = []
var _map_military_seed := -1
var _map_bairros: Array[Vector2i] = []
var _map_bairros_seed := -1


## Builds the window layer for [param g]. Call once after the HUD exists.
func setup(g: GameSession) -> void:
	game = g
	layer = 10
	Settings.changed.connect(func(_section: String) -> void: refresh_labels())
	Pad.device_changed.connect(func(_on: bool) -> void: refresh_labels())
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UITheme.build()
	add_child(_root)
	_layout = (Settings.values.get("windows", {}) as Dictionary).duplicate(true)
	_make_window("inventory", "win_inventory")
	_make_window("health", "win_health")
	_make_window("skills", "win_skills")
	_make_window("map", "win_map")
	_make_window("build", "win_build")
	_make_window("crafting", "win_crafting")
	_make_window("journal", "win_journal")
	_make_window("catalog", "win_catalog")
	_make_window("npc", "win_npc")
	_build_context()


# --- Public API ------------------------------------------------------------

## True when any window or the context menu is open (blocks attacks/aim).
func blocks_input() -> bool:
	return not _order.is_empty() or _ctx.visible


## True when the open windows still let the character walk (not while
## typing in a text field such as the catalog search).
func allows_movement() -> bool:
	if _ctx.visible or get_viewport().gui_get_focus_owner() is LineEdit:
		return false
	for n: String in _order:
		if n in MOVE_BLOCKING:
			return false
	return true


## Opens or closes window [param win_name].
func toggle(win_name: String) -> void:
	if not _wins.has(win_name):
		return
	if (_wins[win_name] as Control).visible:
		close_window(win_name)
	else:
		open_window(win_name)


## Shows a window (rebuilding its content) and brings it to the front.
## Opens the health window on body part [param part] (the HUD body's click).
func show_health_part(part: String) -> void:
	_health_part = part
	open_window("health")


func open_window(win_name: String) -> void:
	var win: Control = _wins[win_name]
	if win_name == "crafting" and not win.visible and _craft_prop == "":
		_craft_filter = ""
	_rebuild(win_name)
	if not win.visible:
		win.visible = true
		# hidden until it has been fitted to its content (no flash of empty space)
		win.modulate.a = 0.0
		_place(win_name)
		_fit_window(win_name)
		UIUtil.sfx("ui_open")
	_raise(win_name)


## Hides a window.
func close_window(win_name: String) -> void:
	var win: Control = _wins.get(win_name)
	if win == null or not win.visible:
		return
	win.visible = false
	_order.erase(win_name)
	if win_name == "inventory":
		_clear_loot()
	elif win_name == "crafting":
		_craft_prop = ""
	UIUtil.sfx("ui_close")


## Closes the context menu or the top-most window. Returns true if something closed.
func close_top() -> bool:
	if _ctx.visible:
		_hide_context()
		return true
	if _order.is_empty():
		return false
	close_window(str(_order.back()))
	return true


## Closes everything.
func close_all() -> void:
	_hide_context()
	for n: String in _order.duplicate():
		close_window(n)


## Per-frame update: container reach check and change-driven refresh.
func update_windows(delta: float) -> void:
	if _has_container and game.player.world_pos.distance_to(_loot_origin) > LOOT_REACH:
		_clear_loot()
		_sig.erase("inventory")
	if (_wins["npc"] as Control).visible:
		var who := game.npcs.get_npc(_npc_ui.npc_id)
		if who.is_empty() or NpcSystem.pos_of(who).distance_to(game.player.world_pos) > NPC_REACH:
			close_window("npc")
	_update_map_view(delta)
	_refresh_t += delta
	if _refresh_t < REFRESH_S:
		return
	_refresh_t = 0.0
	if get_viewport().gui_is_dragging():
		return
	for n: String in _order:
		var sig := _signature(n)
		if sig != int(_sig.get(n, -1)):
			_rebuild(n)


## Keeps an open map following the player and up to date with what they
## explore while walking.
func _update_map_view(delta: float) -> void:
	if _map_canvas == null or not (_wins["map"] as Control).visible:
		return
	if _map_follow:
		_map_center = game.map_pos()
	_map_tiles_t += delta
	if _map_tiles_t >= MAP_TILE_REFRESH_S:
		_map_tiles_t = 0.0
		_refresh_map_tiles(false, 3)
	_map_canvas.queue_redraw()


## Popup at the mouse with [param opts] = [{label, fn, disabled?}].
func show_context(opts: Array) -> void:
	if opts.is_empty():
		return
	UIUtil.clear_children(_ctx_box)
	for o: Dictionary in opts:
		var b := Button.new()
		b.text = str(o.get("label", "?"))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.flat = true
		b.disabled = bool(o.get("disabled", false))
		var fn: Callable = o.get("fn", Callable())
		b.pressed.connect(func() -> void:
			_hide_context()
			UIUtil.sfx("ui_click")
			if fn.is_valid():
				fn.call())
		_ctx_box.add_child(b)
	_ctx_blocker.visible = true
	_ctx.visible = true
	_ctx.reset_size()
	_ctx_blocker.move_to_front()
	_ctx.move_to_front()
	var mp := _root.get_local_mouse_position()
	var sz := _ctx.get_combined_minimum_size()
	var vs := _root.size
	_ctx.position = Vector2(clampf(mp.x + 4.0, 0.0, maxf(vs.x - sz.x, 0.0)), clampf(mp.y + 4.0, 0.0, maxf(vs.y - sz.y, 0.0)))


## Opens the inventory window with [param cont] (a world container dict) as the loot pane.
func open_loot(cont: Dictionary, title: String) -> void:
	_loot_cont = cont
	_loot_title = title
	_loot_origin = game.player.world_pos
	_has_container = true
	_sig.erase("inventory")
	open_window("inventory")


## Opens the inventory window showing items on the ground around the player.
func open_ground(_x: int, _y: int) -> void:
	_clear_loot()
	open_window("inventory")


## Opens the crafting window, optionally filtered to a category and bound to a station prop.
func open_crafting(filter: String = "", prop: String = "") -> void:
	_craft_filter = filter
	_craft_prop = prop
	_craft_sel = ""
	open_window("crafting")


## Opens the survivor window for the safe-zone survivor [param id]: their
## stock is refilled and a mission offered when due.
func open_npc(id: String) -> void:
	var n := game.npcs.get_npc(id)
	if n.is_empty():
		return
	game.npcs.ensure_stock(n)
	game.npcs.ensure_mission(n)
	if _npc_ui.npc_id != id:
		_npc_ui.tab = "trade"
	_npc_ui.start(id)
	(_titles["npc"] as Label).text = str(n["name"])
	open_window("npc")


## Opens the item catalog, on item [param id] when given.
func open_catalog(id: String = "") -> void:
	if id != "":
		_cat_go(id, false)
	open_window("catalog")


## Opens the crafting window on recipe [param rid].
func open_recipe(rid: String) -> void:
	_craft_filter = ""
	_craft_prop = ""
	_craft_only_ok = false
	_craft_sel = rid
	open_window("crafting")


## Opens the build window on buildable [param bid].
func open_buildable(bid: String) -> void:
	_build_sel = bid
	open_window("build")


## Opens the journal on memory fragment [param fid].
func open_memory(fid: String) -> void:
	_journal_tab = "memories"
	_journal_sel = fid
	open_window("journal")


# --- Window frame ----------------------------------------------------------

func _make_window(win_name: String, title_key: String) -> void:
	var win := PanelContainer.new()
	win.name = "Win_" + win_name
	win.visible = false
	win.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(win)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	win.add_child(v)
	var bar := HBoxContainer.new()
	v.add_child(bar)
	var title := Label.new()
	title.text = Data.t(title_key)
	title.set_meta("title_key", title_key)
	title.add_to_group(&"win_title")
	title.theme_type_variation = &"HeaderLabel"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.mouse_default_cursor_shape = Control.CURSOR_MOVE
	title.gui_input.connect(_on_title_input.bind(win, win_name))
	title.tooltip_text = Data.t("win_layout_hint")
	bar.add_child(title)
	var key := Label.new()
	key.theme_type_variation = &"DimLabel"
	key.text = _key_hint(win_name)
	key.set_meta("win_name", win_name)
	key.add_to_group(&"win_key_hint")
	bar.add_child(key)
	var close := Button.new()
	close.text = " × "
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = Data.t("win_close")
	close.pressed.connect(close_window.bind(win_name))
	bar.add_child(close)
	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	v.add_child(body)
	win.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_raise(win_name)
		_on_edge_input(e, win_name))
	win.mouse_exited.connect(func() -> void:
		if _size_win == "":
			win.mouse_default_cursor_shape = Control.CURSOR_ARROW)
	var grip := ResizeGrip.new()
	grip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win.add_child(grip)
	_wins[win_name] = win
	_bodies[win_name] = body
	_titles[win_name] = title


func _key_hint(win_name: String) -> String:
	var action := {"inventory": "inventory", "health": "health", "skills": "skills", "map": "map",
		"build": "build", "crafting": "crafting", "journal": "journal", "catalog": "catalog"}
	var a := str(action.get(win_name, ""))
	if a == "" or not InputMap.has_action(a):
		return ""
	if Pad.using_pad:
		var pl := Settings.pad_label(a)
		return "[%s]" % pl if pl != "" else ""
	return "[%s]" % Settings.binding_label(a)


## Re-reads window titles and key hints: after a language or key change, or
## when switching between keyboard and controller.
func refresh_labels() -> void:
	for n in get_tree().get_nodes_in_group(&"win_title"):
		if n is Label and is_ancestor_of(n):
			(n as Label).text = Data.t(str(n.get_meta("title_key")))
	for n in get_tree().get_nodes_in_group(&"win_key_hint"):
		if n is Label and is_ancestor_of(n):
			(n as Label).text = _key_hint(str(n.get_meta("win_name")))


func _on_title_input(e: InputEvent, win: Control, win_name: String) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and mb.double_click:
				reset_layout(win_name)
				_drag_win = null
				return
			if not mb.pressed and _drag_win == win:
				_remember(win_name)
			_drag_win = win if mb.pressed else null
			_drag_off = _root.get_local_mouse_position() - win.position
	elif e is InputEventMouseMotion and _drag_win == win:
		if (e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
			var p := _root.get_local_mouse_position() - _drag_off
			win.position = _clamp_pos(p, win.size)
		else:
			_drag_win = null
			_remember(win_name)


## Which edges of window [param win] the point [param at] (window-local) is
## on: -1 left/top, 1 right/bottom, 0 neither, per axis. The grab zone is the
## window's padding, a little wider in the bottom-right corner.
func _edges_at(win: Control, at: Vector2) -> Vector2i:
	var z := EDGE_GRAB
	var e := Vector2i.ZERO
	if at.x < z:
		e.x = -1
	elif at.x > win.size.x - z:
		e.x = 1
	if at.y > win.size.y - z:
		e.y = 1
	elif at.y < z * 0.5:
		e.y = -1
	if at.x > win.size.x - CORNER_GRAB and at.y > win.size.y - CORNER_GRAB:
		e = Vector2i(1, 1)
	return e


const _EDGE_CURSORS := {
	Vector2i(-1, 0): Control.CURSOR_HSIZE, Vector2i(1, 0): Control.CURSOR_HSIZE,
	Vector2i(0, -1): Control.CURSOR_VSIZE, Vector2i(0, 1): Control.CURSOR_VSIZE,
	Vector2i(1, 1): Control.CURSOR_FDIAGSIZE, Vector2i(-1, -1): Control.CURSOR_FDIAGSIZE,
	Vector2i(1, -1): Control.CURSOR_BDIAGSIZE, Vector2i(-1, 1): Control.CURSOR_BDIAGSIZE,
}


func _on_edge_input(e: InputEvent, win_name: String) -> void:
	var win: Control = _wins[win_name]
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := e as InputEventMouseButton
		if mb.pressed:
			var edges := _edges_at(win, mb.position)
			if edges != Vector2i.ZERO:
				begin_resize(win_name, edges, _root.get_local_mouse_position())
				win.accept_event()
		elif _size_win == win_name:
			end_resize()
			win.accept_event()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if _size_win == win_name:
			if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
				resize_to(_root.get_local_mouse_position())
			else:
				end_resize()
			win.accept_event()
		else:
			var edges := _edges_at(win, mm.position)
			win.mouse_default_cursor_shape = _EDGE_CURSORS.get(edges, Control.CURSOR_ARROW)


## Starts resizing window [param win_name] by [param edges] (see
## [method _edges_at]) from the screen point [param mouse].
func begin_resize(win_name: String, edges: Vector2i, mouse: Vector2) -> void:
	var win: Control = _wins[win_name]
	_size_win = win_name
	_size_edges = edges
	_size_from = Rect2(win.position, win.size)
	_size_mouse = mouse
	_raise(win_name)


## Moves the held edges to follow the screen point [param mouse]. The window
## never gets smaller than its content allows nor leaves the screen.
func resize_to(mouse: Vector2) -> void:
	var win: Control = _wins.get(_size_win)
	if win == null:
		return
	var d := mouse - _size_mouse
	var r := _size_from
	var lay: Dictionary = _layout.get(_size_win, {})
	if float(lay.get("w", 0.0)) <= 0.0:
		# first resize: let lists shrink and grow with the window from now on
		_layout[_size_win] = {"x": r.position.x, "y": r.position.y, "w": r.size.x, "h": r.size.y}
		_apply_user_size(_size_win, win)
	var mn := win.get_combined_minimum_size()
	var vs := _root.size
	var left := r.position.x
	var top := r.position.y
	var right := r.end.x
	var bottom := r.end.y
	if _size_edges.x > 0:
		right = clampf(r.end.x + d.x, left + mn.x, vs.x)
	elif _size_edges.x < 0:
		left = clampf(r.position.x + d.x, 0.0, right - mn.x)
	if _size_edges.y > 0:
		bottom = clampf(r.end.y + d.y, top + mn.y, vs.y)
	elif _size_edges.y < 0:
		top = clampf(r.position.y + d.y, 0.0, bottom - mn.y)
	win.position = Vector2(left, top)
	win.size = Vector2(right - left, bottom - top)
	_layout[_size_win] = {"x": left, "y": top, "w": right - left, "h": bottom - top}


## Ends a resize and remembers the new size.
func end_resize() -> void:
	if _size_win == "":
		return
	var n := _size_win
	_size_win = ""
	_remember(n)
	_fit_window(n)


## Puts window [param win_name] back to its natural size and place.
func reset_layout(win_name: String) -> void:
	_layout.erase(win_name)
	_save_layout()
	var win: Control = _wins[win_name]
	if win.visible:
		_rebuild(win_name)
		_place(win_name)
		_fit_window(win_name)


## The size the player gave window [param win_name] (zero when they never
## resized it).
func user_size(win_name: String) -> Vector2:
	var lay: Dictionary = _layout.get(win_name, {})
	return Vector2(float(lay.get("w", 0.0)), float(lay.get("h", 0.0)))


func _remember(win_name: String) -> void:
	var win: Control = _wins[win_name]
	var lay: Dictionary = _layout.get(win_name, {"w": 0.0, "h": 0.0})
	lay["x"] = win.position.x
	lay["y"] = win.position.y
	if float(lay.get("w", 0.0)) > 0.0:
		lay["w"] = win.size.x
		lay["h"] = win.size.y
	_layout[win_name] = lay
	_save_layout()


func _save_layout() -> void:
	Settings.values["windows"] = _layout.duplicate(true)
	Settings.save_settings()


## A resized window: lists and scroll areas stop fitting their content and
## stretch with the window instead (down to a small floor), and the map
## canvas does the same.
func _apply_user_size(win_name: String, win: Control) -> void:
	var body: Control = _bodies[win_name]
	for c: Node in win.find_children("*", "Control", true, false):
		var cc := c as Control
		if cc.has_meta("fit"):
			cc.custom_minimum_size.y = (cc.get_meta("fit") as Vector2).x
			_stretch_up(cc, body, true, false)
		elif cc.has_meta("grow"):
			cc.custom_minimum_size = cc.get_meta("grow")
			_stretch_up(cc, body, true, true)


## Sets the expand flag on [param c] and on every container between it and
## [param body], so extra window space reaches it.
func _stretch_up(c: Control, body: Control, vertical: bool, horizontal: bool) -> void:
	var n: Control = c
	while n != null and n != body:
		if vertical:
			n.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if horizontal:
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n = n.get_parent() as Control


func _clamp_pos(p: Vector2, sz: Vector2) -> Vector2:
	var vs := _root.size
	return Vector2(clampf(p.x, 0.0, maxf(vs.x - sz.x, 0.0)), clampf(p.y, 0.0, maxf(vs.y - sz.y, 0.0)))


func _place(win_name: String) -> void:
	var win: Control = _wins[win_name]
	win.reset_size()
	var vs := _root.size
	var sz := win.size
	var p := (vs - sz) * 0.5
	match win_name:
		"health":
			p.x = vs.x - sz.x - 24.0
		"skills":
			p.x = 24.0
	var lay: Dictionary = _layout.get(win_name, {})
	if lay.has("x"):
		p = Vector2(float(lay["x"]), float(lay["y"]))
	win.position = _clamp_pos(p, sz)


func _raise(win_name: String) -> void:
	_order.erase(win_name)
	_order.append(win_name)
	(_wins[win_name] as Control).move_to_front()
	if _ctx.visible:
		_ctx_blocker.move_to_front()
		_ctx.move_to_front()


func _rebuild(win_name: String) -> void:
	var body: Control = _bodies[win_name]
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	match win_name:
		"inventory":
			_build_inventory(body)
		"health":
			_build_health(body)
		"skills":
			_build_skills(body)
		"map":
			_build_map(body)
		"build":
			_build_build(body)
		"crafting":
			_build_crafting(body)
		"journal":
			_build_journal(body)
		"catalog":
			_build_catalog(body)
		"npc":
			_npc_ui.build(self, body)
	_sig[win_name] = _signature(win_name)
	var win: Control = _wins[win_name]
	if win.visible:
		_fit_window(win_name)


## Marks a list or scroll area to shrink to what it shows: its height
## becomes its content's, between [param floor_h] and [param cap] (then it
## scrolls). Applied by [method _fit_window].
func _fit_to_content(c: Control, cap: float, floor_h: float = FIT_FLOOR) -> void:
	c.set_meta("fit", Vector2(floor_h, cap))


## Shrinks window [param win_name] to its content, so no empty band is left
## under it. Runs once at the end of this frame and again on the next one:
## wrapped labels only know their real height after the window has laid
## them out at their final width.
func _fit_window(win_name: String) -> void:
	_fit_now.call_deferred(win_name)
	await get_tree().process_frame
	_fit_now(win_name)


func _fit_now(win_name: String) -> void:
	var win: Control = _wins.get(win_name)
	if win == null or not win.visible:
		return
	for c: Node in win.find_children("*", "Control", true, false):
		if not c.has_meta("fit"):
			continue
		var f: Vector2 = c.get_meta("fit")
		var want := f.x
		if c is ItemList:
			var il := c as ItemList
			if il.item_count > 0:
				il.force_update_list_size()
				var sb := il.get_theme_stylebox(&"panel")
				want = il.get_item_rect(il.item_count - 1).end.y + sb.get_minimum_size().y + 4.0
		elif c is ScrollContainer and c.get_child_count() > 0:
			want = (c.get_child(0) as Control).get_combined_minimum_size().y + 4.0
		(c as Control).custom_minimum_size.y = clampf(want, f.x, f.y)
	var us := user_size(win_name)
	if us.x > 0.0:
		_apply_user_size(win_name, win)
	win.reset_size()
	if us.x > 0.0:
		var mn := win.get_combined_minimum_size()
		win.size = Vector2(minf(maxf(us.x, mn.x), _root.size.x), minf(maxf(us.y, mn.y), _root.size.y))
	var lay: Dictionary = _layout.get(win_name, {})
	var at := win.position
	if lay.has("x") and _size_win != win_name and _drag_win != win:
		at = Vector2(float(lay["x"]), float(lay["y"]))
	win.position = _clamp_pos(at, win.size)
	win.modulate.a = 1.0


## Cheap hash of what a window shows; a change triggers a rebuild.
func _signature(win_name: String) -> int:
	var s := game.survivor
	match win_name:
		"inventory", "crafting", "build":
			var parts: Array = [_has_container, _loot_title, game.player.tile()]
			for inv in s.inventories():
				parts.append(_items_sig((inv as Inventory).items))
			for slot: String in Survivor.EQUIP_SLOTS:
				var it: Dictionary = s.equip[slot]
				parts.append(str(it.get("id", "")) + ":" + str(it.get("n", 0)))
			if win_name == "inventory":
				parts.append(_items_sig(_loot_items_raw()))
				parts.append(s.hotbar.hash())
			else:
				parts.append(_craft_sel + _build_sel + _craft_filter + str(_craft_only_ok))
				parts.append(s.skills.total_levels())
			return parts.hash()
		"health":
			var b := s.body
			return [int(b.health), b.wounds.hash(), int(b.pain()), int(b.sickness * 20.0),
				int(b.food_poison * 20.0), int(b.painkiller * 10.0), _health_part, s.count_tag("medical"),
				_items_sig(s.main.items)].hash()
		"skills":
			var arr: Array = []
			for k: String in Skills.IDS:
				arr.append(s.skills.level(k))
				arr.append(int(s.skills.progress(k) * 50.0))
			arr.append(s.stats.hash())
			return arr.hash()
		"journal":
			var story_v: int = game.story.view_version() if game.story != null else 0
			return [s.profile.get("memories", []).hash(), _journal_sel, _journal_tab, s.stats.hash(), story_v].hash()
		"catalog":
			var cparts: Array = [_cat_sel, _cat_back.size(), s.pinned, s.skills.total_levels(), game.player.tile()]
			for inv in s.inventories():
				cparts.append(_items_sig((inv as Inventory).items))
			for slot: String in Survivor.EQUIP_SLOTS:
				cparts.append(str((s.equip[slot] as Dictionary).get("id", "")))
			return cparts.hash()
		"npc":
			return _npc_ui.signature(self)
		"map":
			return 0
	return 0


func _items_sig(items: Array) -> int:
	var arr: Array = []
	for it: Dictionary in items:
		arr.append([it.get("id", ""), it.get("n", 1), snappedf(float(it.get("c", 1.0)), 0.05),
			snappedf(float(it.get("fl", 0.0)), 0.05), it.get("ammo", 0), Items.freshness(it)])
	return arr.hash()


# --- Context menu ----------------------------------------------------------

func _build_context() -> void:
	_ctx_blocker = Control.new()
	_ctx_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ctx_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_ctx_blocker.visible = false
	_ctx_blocker.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_hide_context())
	_root.add_child(_ctx_blocker)
	_ctx = PanelContainer.new()
	_ctx.visible = false
	_ctx.theme_type_variation = &"InsetPanel"
	_root.add_child(_ctx)
	_ctx_box = VBoxContainer.new()
	_ctx_box.add_theme_constant_override("separation", 0)
	_ctx.add_child(_ctx_box)


func _hide_context() -> void:
	_ctx.visible = false
	_ctx_blocker.visible = false


# --- Small widgets -----------------------------------------------------------

func _label(text: String, variation: StringName = &"", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, fn: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = disabled
	b.pressed.connect(func() -> void:
		UIUtil.sfx("ui_click")
		fn.call())
	return b


func _scroll(min_size: Vector2) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = min_size
	_fit_to_content(sc, min_size.y)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	return sc


func _vbox(sep: int = 4) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", sep)
	return v


func _bar(value: float, max_value: float, w: float = 120.0) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = max_value
	pb.value = value
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(w, 10.0)
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pb


func _icon_rect(id: String, px: float) -> Control:
	var tex := Data.item_icon(id)
	if tex:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.custom_minimum_size = Vector2(px, px)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tr
	# Fallback: a category-tinted square so missing icons never break layout.
	var cr := ColorRect.new()
	cr.custom_minimum_size = Vector2(px, px)
	var h := float(hash(str(Data.item(id).get("category", "misc"))) % 360) / 360.0
	cr.color = Color.from_hsv(h, 0.25, 0.35)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return cr


func _item_tooltip(it: Dictionary) -> String:
	var id := str(it.get("id", ""))
	var def := Data.item(id)
	var lines: PackedStringArray = [Items.label(it)]
	var desc := Data.l(def.get("desc", ""))
	if desc != "":
		lines.append(desc)
	lines.append(Data.t("win_weight", [UIUtil.fmt_num(Items.weight(it), 2)]))
	if it.has("c") and (def.has("melee") or def.has("firearm") or def.has("clothing") or def.has("durability") or def.has("tool")):
		lines.append(Data.t("win_condition", [int(round(float(it["c"]) * 100.0))]))
	if def.has("melee"):
		var m: Dictionary = def["melee"]
		lines.append(Data.t("win_melee_stats", [UIUtil.fmt_num(float(m.get("damage", 0.0))),
			UIUtil.fmt_num(float(m.get("range", 0.0))), UIUtil.fmt_num(float(m.get("speed", m.get("rate", 1.0))))]))
	if def.has("firearm"):
		var f: Dictionary = def["firearm"]
		lines.append(Data.t("win_gun_stats", [UIUtil.fmt_num(float(f.get("damage", 0.0))), int(f.get("range", 0)),
			int(it.get("ammo", 0)), int(f.get("mag", 0)), Data.item_name(str(f.get("ammo", "")))]))
	if def.has("food"):
		var fd: Dictionary = def["food"]
		lines.append(Data.t("win_food_stats", [int(fd.get("hunger", 0)), int(fd.get("calories", 0))]))
	if it.has("bat"):
		# "bat" is hours of charge left; show it against a fresh battery.
		var full := maxf(float(Data.item(str(it["id"])).get("electronics", {}).get("battery_hours", 8.0)), 0.01)
		lines.append(Data.t("win_battery", [clampi(roundi(float(it["bat"]) / full * 100.0), 0, 100)]))
	return "\n".join(lines)


# --- Inventory -------------------------------------------------------------

func _clear_loot() -> void:
	_loot_cont = {}
	_loot_title = ""
	_has_container = false


func _loot_cap() -> float:
	return float(_loot_cont.get("cap", 50.0))


func _loot_items_raw() -> Array:
	if _has_container:
		return _loot_cont.get("items", [])
	var out: Array = []
	for e: Dictionary in _ground_entries():
		out.append(e["it"])
	return out


## Items lying on the player's tile and reachable neighbours: [{it, x, y}].
func _ground_entries() -> Array:
	var out: Array = []
	var w := game.world
	var pt := game.player.tile()
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var x := pt.x + dx
			var y := pt.y + dy
			if not w.in_bounds(x, y) or not w.ground.has(w.idx(x, y)):
				continue
			if not _reachable(pt.x, pt.y, dx, dy):
				continue
			for it: Dictionary in w.ground[w.idx(x, y)]:
				out.append({"it": it, "x": x, "y": y})
	return out


func _orth_open(x: int, y: int, dx: int, dy: int) -> bool:
	var e := WorldData.crossing_edge(x, y, dx, dy)
	return e.is_empty() or not game.world.edge_blocks_move(int(e[0]), int(e[1]), int(e[2]))


func _reachable(x: int, y: int, dx: int, dy: int) -> bool:
	if dx == 0 and dy == 0:
		return true
	if dx == 0 or dy == 0:
		return _orth_open(x, y, dx, dy)
	return (_orth_open(x, y, dx, 0) and _orth_open(x + dx, y, 0, dy)) or \
		(_orth_open(x, y, 0, dy) and _orth_open(x, y + dy, dx, 0))


func _build_inventory(body: Control) -> void:
	var s := game.survivor
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(h)

	# Player pane.
	var left := _vbox(6)
	left.custom_minimum_size = Vector2(410.0, 0.0)
	h.add_child(left)
	var wt := _label(Data.t("win_carry", [UIUtil.fmt_num(s.carried_weight()), UIUtil.fmt_num(s.carry_limit())]))
	if s.encumbrance() > 1.0:
		wt.theme_type_variation = &"AccentLabel"
		wt.text += "  " + Data.t("win_encumbered")
	left.add_child(wt)
	var slots := GridContainer.new()
	slots.columns = ceili(Survivor.EQUIP_SLOTS.size() / 2.0)
	slots.add_theme_constant_override("h_separation", 3)
	left.add_child(slots)
	for slot: String in Survivor.EQUIP_SLOTS:
		slots.add_child(_equip_slot(slot))
	var sc := _scroll(Vector2(410.0, 380.0))
	var main_loc := {"k": "main"}
	sc.set_drag_forwarding(Callable(), _can_drop.bind(main_loc), _drop.bind(main_loc))
	left.add_child(sc)
	var list := _vbox(1)
	list.mouse_filter = Control.MOUSE_FILTER_PASS
	sc.add_child(list)
	var mh := _section(Data.t("win_main_inv", [UIUtil.fmt_num(s.main.total_weight())]), main_loc)
	list.add_child(mh)
	if s.main.items.is_empty():
		list.add_child(_label("  " + Data.t("win_empty"), &"DimLabel"))
	for it: Dictionary in s.main.items:
		list.add_child(_item_row(it, main_loc, main_loc))
	var b := s.bag()
	if b:
		var bag_loc := {"k": "bag"}
		list.add_child(_section(Data.t("win_bag_inv", [Data.item_name(str(s.bag_item()["id"])),
			UIUtil.fmt_num(b.total_weight()), UIUtil.fmt_num(b.capacity)]), bag_loc))
		if b.items.is_empty():
			list.add_child(_label("  " + Data.t("win_empty"), &"DimLabel"))
		for it: Dictionary in b.items:
			list.add_child(_item_row(it, bag_loc, bag_loc))

	# Loot pane.
	var right := _vbox(6)
	right.custom_minimum_size = Vector2(380.0, 0.0)
	h.add_child(right)
	var loot_loc := {"k": "loot"}
	var head := HBoxContainer.new()
	right.add_child(head)
	var title := ""
	if _has_container:
		var inv := Inventory.new(_loot_cont.get("items", []), _loot_cap())
		title = "%s  (%s / %s kg)" % [_loot_title, UIUtil.fmt_num(inv.total_weight()), UIUtil.fmt_num(inv.capacity)]
	else:
		title = Data.t("win_ground")
	var tl := _label(title)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	head.add_child(tl)
	if _has_container:
		head.add_child(_button(Data.t("win_show_ground"), func() -> void:
			_clear_loot()
			_rebuild("inventory")))
	head.add_child(_button(Data.t("win_take_all"), _take_all, _loot_items_raw().is_empty()))
	right.add_child(_nearby_containers())
	var sc2 := _scroll(Vector2(380.0, 380.0))
	sc2.set_drag_forwarding(Callable(), _can_drop.bind(loot_loc), _drop.bind(loot_loc))
	right.add_child(sc2)
	var list2 := _vbox(1)
	list2.mouse_filter = Control.MOUSE_FILTER_PASS
	sc2.add_child(list2)
	if _has_container:
		for it: Dictionary in _loot_cont.get("items", []):
			list2.add_child(_item_row(it, {"k": "cont"}, loot_loc))
	else:
		for e: Dictionary in _ground_entries():
			list2.add_child(_item_row(e["it"], {"k": "ground", "x": int(e["x"]), "y": int(e["y"])}, loot_loc))
	if _loot_items_raw().is_empty():
		list2.add_child(_label("  " + Data.t("win_empty"), &"DimLabel"))
	body.add_child(_label(Data.t("win_inv_help"), &"SmallLabel"))


func _section(text: String, loc: Dictionary) -> Control:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = &"DimLabel"
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	l.set_drag_forwarding(Callable(), _can_drop.bind(loc), _drop.bind(loc))
	return l


## Buttons for other containers within reach, so the player can hop between them.
func _nearby_containers() -> Control:
	var flow := HFlowContainer.new()
	var w := game.world
	var pt := game.player.tile()
	var seen := {}
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var x := pt.x + dx
			var y := pt.y + dy
			if not w.in_bounds(x, y) or not _reachable(pt.x, pt.y, dx, dy):
				continue
			for oid: int in w.obj_at.get(w.idx(x, y), []):
				if seen.has(oid):
					continue
				seen[oid] = true
				var o: Dictionary = w.objects.get(oid, {})
				if not o.has("cont") or not (o["cont"] is Dictionary):
					continue
				var is_open := _has_container and is_same(o["cont"], _loot_cont)
				var b := _button(Data.t("prop_" + str(o.get("type", ""))), func() -> void:
					game.interactions.open_object_container(oid), is_open)
				b.custom_minimum_size = Vector2(0.0, 24.0)
				flow.add_child(b)
	return flow


func _item_row(it: Dictionary, loc: Dictionary, drop_loc: Dictionary) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.flat = true
	b.custom_minimum_size = Vector2(0.0, ROW_H)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = _item_tooltip(it)
	var hb := HBoxContainer.new()
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 4.0
	hb.offset_right = -6.0
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 8)
	b.add_child(hb)
	hb.add_child(_icon_rect(str(it.get("id", "")), ICON_PX))
	var name_l := _label(Items.label(it))
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.clip_text = true
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var fr := Items.freshness(it)
	if fr == "rotten" or float(it.get("c", 1.0)) <= 0.0:
		name_l.theme_type_variation = &"AccentLabel"
	hb.add_child(name_l)
	var wl := _label(UIUtil.fmt_num(Items.weight(it), 2), &"DimLabel")
	wl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(wl)
	b.gui_input.connect(_on_row_input.bind(it, loc, b))
	b.set_drag_forwarding(_get_drag.bind(it, loc, b), _can_drop.bind(drop_loc), _drop.bind(drop_loc))
	return b


func _equip_slot(slot: String) -> Button:
	var it: Dictionary = game.survivor.equip.get(slot, {})
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(SLOT_PX, SLOT_PX)
	var slot_name := Data.t("slot_" + slot)
	if it.is_empty():
		b.tooltip_text = slot_name
		var l := _label(Data.t("slot_short_" + slot), &"SmallLabel")
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.modulate = Color(1, 1, 1, 0.45)
		b.add_child(l)
	else:
		b.tooltip_text = slot_name + "\n" + _item_tooltip(it)
		var ic := _icon_rect(str(it["id"]), SLOT_PX - 8.0)
		ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ic.offset_left = 4.0
		ic.offset_top = 4.0
		ic.offset_right = -4.0
		ic.offset_bottom = -4.0
		b.add_child(ic)
	var loc := {"k": "equip", "slot": slot}
	b.gui_input.connect(func(e: InputEvent) -> void:
		var cur: Dictionary = game.survivor.equip.get(slot, {})
		if cur.is_empty() or not (e is InputEventMouseButton) or not (e as InputEventMouseButton).pressed:
			return
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			show_context(_item_actions(cur, loc))
			b.accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
			_move(cur, loc, {"k": "main"})
			b.accept_event())
	b.set_drag_forwarding(func(_at: Vector2) -> Variant:
		var cur: Dictionary = game.survivor.equip.get(slot, {})
		if cur.is_empty():
			return null
		return _get_drag(_at, cur, loc, b), _can_drop.bind(loc), _drop.bind(loc))
	return b


func _on_row_input(e: InputEvent, it: Dictionary, loc: Dictionary, row: Control) -> void:
	if not (e is InputEventMouseButton) or not (e as InputEventMouseButton).pressed:
		return
	var mb := e as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		show_context(_item_actions(it, loc))
		row.accept_event()
	elif mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
		_quick_move(it, loc)
		row.accept_event()


func _quick_move(it: Dictionary, loc: Dictionary) -> void:
	match str(loc["k"]):
		"cont", "ground":
			_take(it, loc)
		"main", "bag":
			_move(it, loc, {"k": "loot"})


func _get_drag(_at: Vector2, it: Dictionary, loc: Dictionary, ctrl: Control) -> Variant:
	var pv := HBoxContainer.new()
	pv.add_child(_icon_rect(str(it.get("id", "")), ICON_PX))
	pv.add_child(_label(Items.label(it)))
	pv.modulate = Color(1, 1, 1, 0.85)
	ctrl.set_drag_preview(pv)
	return {"dc_item": it, "from": loc}


func _can_drop(_at: Vector2, data: Variant, loc: Dictionary) -> bool:
	if not (data is Dictionary) or not (data as Dictionary).has("dc_item"):
		return false
	var d := data as Dictionary
	var from: Dictionary = d["from"]
	if _same_place(from, loc):
		return false
	return _can_add(_resolve(loc), d["dc_item"], from)


func _drop(_at: Vector2, data: Variant, loc: Dictionary) -> void:
	var d := data as Dictionary
	var count := -1
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SHIFT):
		count = 1
	_move(d["dc_item"], d["from"], loc, count)


## "loot" is a view, not a place: resolve it to the open container or the player's tile.
func _resolve(loc: Dictionary) -> Dictionary:
	if str(loc.get("k", "")) != "loot":
		return loc
	if _has_container:
		return {"k": "cont"}
	var pt := game.player.tile()
	return {"k": "ground", "x": pt.x, "y": pt.y}


func _same_place(a: Dictionary, b: Dictionary) -> bool:
	var ka := str(a.get("k", ""))
	var kb := str(b.get("k", ""))
	if kb == "loot":
		return ka == "cont" or ka == "ground"
	if ka != kb:
		return false
	if ka == "equip":
		return str(a.get("slot", "")) == str(b.get("slot", ""))
	if ka == "ground":
		return int(a.get("x", 0)) == int(b.get("x", 0)) and int(a.get("y", 0)) == int(b.get("y", 0))
	return true


func _can_add(dst: Dictionary, it: Dictionary, from: Dictionary = {}) -> bool:
	var s := game.survivor
	var w := Items.weight(it)
	var from_player := str(from.get("k", "")) in ["main", "bag", "equip"]
	match str(dst.get("k", "")):
		"main":
			return from_player or s.carried_weight() + w <= s.carry_limit() * 1.5 + 0.001
		"bag":
			var b := s.bag()
			return b != null and not is_same(it, s.bag_item()) and b.can_fit(it)
		"equip":
			var slot := str(dst.get("slot", ""))
			if slot in HAND_SLOTS:
				return Items.wear_slot(str(it.get("id", ""))) == "" or Data.item(str(it.get("id", ""))).has("melee")
			return Items.wear_slot(str(it.get("id", ""))) == slot
		"cont":
			return Inventory.new(_loot_cont.get("items", []), _loot_cap()).can_fit(it)
		"ground":
			return true
	return false


func _remove_from(src: Dictionary, it: Dictionary) -> bool:
	var s := game.survivor
	match str(src.get("k", "")):
		"main":
			return s.main.remove(it)
		"bag":
			var b := s.bag()
			return b != null and b.remove(it)
		"equip":
			var slot := str(src.get("slot", ""))
			if is_same(s.equip.get(slot, {}), it):
				s.equip[slot] = {}
				game.player.refresh_look()
				return true
			return false
		"cont":
			return Inventory.new(_loot_cont.get("items", []), _loot_cap()).remove(it)
		"ground":
			var x := int(src["x"])
			var y := int(src["y"])
			var arr := game.world.ground_items(x, y)
			for i in arr.size():
				if is_same(arr[i], it):
					arr.remove_at(i)
					game.world.cleanup_ground(x, y)
					game.renderer.refresh_tile(Vector2i(x, y))
					return true
			game.world.cleanup_ground(x, y)
			return false
	return false


func _add_to(dst: Dictionary, it: Dictionary) -> void:
	var s := game.survivor
	match str(dst.get("k", "")):
		"main":
			s.main.add(it)
		"bag":
			s.bag().add(it)
		"equip":
			s.equip_item(it, str(dst["slot"]))
			game.player.refresh_look()
		"cont":
			if it.has("age"):
				it["ts"] = game.clock.hours
			Inventory.new(_loot_cont.get("items", []), _loot_cap()).add(it)
		"ground":
			var x := int(dst["x"])
			var y := int(dst["y"])
			game.world.drop_item(x, y, it)
			game.renderer.refresh_tile(Vector2i(x, y))


## Moves [param it] (or [param count] units of it) from [param src] to [param dst].
func _move(it: Dictionary, src: Dictionary, dst_view: Dictionary, count: int = -1) -> bool:
	var dst := _resolve(dst_view)
	if _same_place(src, dst_view) or _same_place(src, dst):
		return false
	# Clothing goes on with a short timed action (cancellable): stage it in the main inventory.
	if str(dst.get("k", "")) == "equip" and not (str(dst["slot"]) in HAND_SLOTS):
		var staged := it
		if str(src.get("k", "")) != "main" and str(src.get("k", "")) != "bag":
			var main_items: Array = game.survivor.main.items
			var before := main_items.size()
			if not _move(it, src, {"k": "main"}):
				return false
			# Inventory.add stores a copy: wear that copy, not the original.
			if main_items.size() > before:
				staged = main_items.back()
		game.interactions.equip_wear(staged)
		_after_move()
		return true
	var n := int(it.get("n", 1))
	if count > 0 and count < n:
		var part := it.duplicate(true)
		part["n"] = count
		if not _can_add(dst, part, src):
			_full_message(dst)
			return false
		it["n"] = n - count
		_add_to(dst, part)
	else:
		if not _can_add(dst, it, src):
			_full_message(dst)
			return false
		if not _remove_from(src, it):
			return false
		_add_to(dst, it)
	if str(src.get("k", "")) == "equip" and str(src.get("slot", "")) == "primary":
		game.player.refresh_look()
	_after_move()
	return true


func _after_move() -> void:
	Audio.play_at("loot", game.player.world_pos, -14.0)
	_sig.clear()
	for n: String in _order:
		_rebuild(n)


func _full_message(dst: Dictionary) -> void:
	match str(dst.get("k", "")):
		"main":
			game.message(Data.t("msg_too_heavy"), "info")
		"bag", "cont":
			game.message(Data.t("msg_container_full"), "info")
		"equip":
			game.message(Data.t("msg_cant_equip"), "info")


## Takes a loot item into the main inventory, falling back to the bag.
func _take(it: Dictionary, loc: Dictionary, count: int = -1) -> bool:
	var s := game.survivor
	var probe := it
	if count > 0 and count < int(it.get("n", 1)):
		probe = it.duplicate()
		probe["n"] = count
	if _can_add({"k": "main"}, probe, loc):
		return _move(it, loc, {"k": "main"}, count)
	if s.bag() and _can_add({"k": "bag"}, probe, loc):
		return _move(it, loc, {"k": "bag"}, count)
	game.message(Data.t("msg_too_heavy"), "info")
	return false


func _take_all() -> void:
	var moved := 0
	if _has_container:
		for it: Dictionary in (_loot_cont.get("items", []) as Array).duplicate():
			if not _take(it, {"k": "cont"}):
				break
			moved += 1
	else:
		for e: Dictionary in _ground_entries():
			if not _take(e["it"], {"k": "ground", "x": int(e["x"]), "y": int(e["y"])}):
				break
			moved += 1
	if moved > 0:
		_after_move()


func _item_actions(it: Dictionary, loc: Dictionary) -> Array:
	var out: Array = []
	var s := game.survivor
	var ia := game.interactions
	var id := str(it.get("id", ""))
	var def := Data.item(id)
	var cat := str(def.get("category", "misc"))
	var k := str(loc.get("k", ""))
	var n := int(it.get("n", 1))
	if k == "cont" or k == "ground":
		out.append({"label": Data.t("ctx_take"), "fn": func() -> void: _take(it, loc)})
		if n > 1:
			out.append({"label": Data.t("ctx_take_one"), "fn": func() -> void: _take(it, loc, 1)})
		return out
	# Primary use by category.
	match cat:
		"food":
			out.append({"label": Data.t("ctx_eat"), "fn": func() -> void: ia.eat(it, 1.0)})
			out.append({"label": Data.t("ctx_eat_half"), "fn": func() -> void: ia.eat(it, 0.5)})
		"drink":
			out.append({"label": Data.t("ctx_drink"), "fn": func() -> void: ia.drink_item(it)})
		"fluid_container":
			if str(it.get("ft", "empty")) in ["water", "tainted_water"] and float(it.get("fl", 0.0)) > 0.0:
				out.append({"label": Data.t("ctx_drink"), "fn": func() -> void: ia.drink_item(it)})
			if float(it.get("fl", 0.0)) > 0.0:
				out.append({"label": Data.t("ctx_empty_fluid"), "fn": func() -> void:
					Interactions.set_fluid(it, "empty", 0.0)
					_after_move()})
		"medical":
			var act := str(def.get("medical", {}).get("action", ""))
			if act in PILL_ACTIONS:
				out.append({"label": Data.t("ctx_take_pill"), "fn": func() -> void: ia.use_medical(it, "")})
			else:
				out.append({"label": Data.t("ctx_apply"), "fn": func() -> void: ia.use_medical(it, "")})
				out.append({"label": Data.t("ctx_open_health"), "fn": func() -> void: open_window("health")})
		"book":
			out.append({"label": Data.t("ctx_read"), "fn": func() -> void: ia.read(it)})
		"memory":
			out.append({"label": Data.t("ctx_read"), "fn": func() -> void: ia.read_memory(it)})
		"electronics":
			out.append({"label": Data.t("ctx_use"), "fn": func() -> void: ia.use_item(it)})
		"clothing", "bag":
			if k != "equip":
				out.append({"label": Data.t("ctx_wear"), "fn": func() -> void: ia.equip_wear(it)})
	if k != "cont" and k != "ground":
		out.append_array(ItemUses.options(game, it))
	if BuildSystem.is_placeable_item(id) and k != "equip":
		out.append({"label": Data.t("ctx_place"), "fn": func() -> void: BuildSystem.begin_place_item(game, it)})
	if k == "equip":
		out.append({"label": Data.t("ctx_unequip"), "fn": func() -> void: _move(it, loc, {"k": "main"})})
	elif Items.wear_slot(id) == "" or def.has("melee"):
		out.append({"label": Data.t("ctx_equip_primary"), "fn": func() -> void: _move(it, loc, {"k": "equip", "slot": "primary"})})
		var two := bool(def.get("melee", def.get("firearm", {})).get("two_handed", false))
		if not two:
			out.append({"label": Data.t("ctx_equip_secondary"), "fn": func() -> void: _move(it, loc, {"k": "equip", "slot": "secondary"})})
	if def.has("firearm") and int(it.get("ammo", 0)) > 0:
		out.append({"label": Data.t("ctx_unload"), "fn": func() -> void: _unload(it)})
	out.append({"label": Data.t("ctx_hotbar"), "fn": func() -> void: show_context(_hotbar_options(id))})
	if k == "main" and s.bag() and not is_same(it, s.bag_item()):
		out.append({"label": Data.t("ctx_to_bag"), "fn": func() -> void: _move(it, loc, {"k": "bag"})})
	if k == "bag":
		out.append({"label": Data.t("ctx_to_main"), "fn": func() -> void: _move(it, loc, {"k": "main"})})
	if _has_container:
		out.append({"label": Data.t("ctx_put", [_loot_title]), "fn": func() -> void: _move(it, loc, {"k": "loot"})})
	if n > 1 and k != "equip":
		out.append({"label": Data.t("ctx_split"), "fn": func() -> void: _split(it, loc)})
	out.append({"label": Data.t("ctx_drop"), "fn": func() -> void:
		var pt := game.player.tile()
		_move(it, loc, {"k": "ground", "x": pt.x, "y": pt.y})})
	out.append({"label": Data.t("act_view_catalog"), "fn": func() -> void: open_catalog(id)})
	return out


func _hotbar_options(id: String) -> Array:
	var s := game.survivor
	var out: Array = []
	for i in s.hotbar.size():
		var cur := str(s.hotbar[i])
		var lbl := Data.t("ctx_hotbar_slot", [i + 1, Data.item_name(cur) if cur != "" else "—"])
		out.append({"label": lbl, "fn": func() -> void:
			for j in s.hotbar.size():
				if str(s.hotbar[j]) == id:
					s.hotbar[j] = ""
			s.hotbar[i] = id
			_sig.clear()})
	if id in s.hotbar:
		out.append({"label": Data.t("ctx_hotbar_clear"), "fn": func() -> void:
			for j in s.hotbar.size():
				if str(s.hotbar[j]) == id:
					s.hotbar[j] = ""})
	return out


func _split(it: Dictionary, loc: Dictionary) -> void:
	var n := int(it.get("n", 1))
	if n < 2:
		return
	var half := n / 2
	it["n"] = n - half
	var part := it.duplicate(true)
	part["n"] = half
	match str(loc.get("k", "")):
		"main":
			game.survivor.main.items.append(part)
		"bag":
			game.survivor.bag().items.append(part)
	_after_move()


func _unload(it: Dictionary) -> void:
	var f: Dictionary = Data.item(str(it["id"])).get("firearm", {})
	var ammo_id := str(f.get("ammo", ""))
	var count := int(it.get("ammo", 0))
	if ammo_id == "" or count <= 0 or not Data.items.has(ammo_id):
		return
	it["ammo"] = 0
	var a := Items.make(ammo_id, count, game.clock.hours)
	if not game.survivor.give(a):
		var pt := game.player.tile()
		game.world.drop_item(pt.x, pt.y, a)
		game.renderer.refresh_tile(pt)
	Audio.play_at("reload", game.player.world_pos, -10.0)
	_after_move()


# --- Health ----------------------------------------------------------------

func _build_health(body: Control) -> void:
	var s := game.survivor
	var b := s.body
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	body.add_child(top)
	top.add_child(_label(Data.t("win_health_total", [int(round(b.health))])))
	top.add_child(_bar(b.health, 100.0, 220.0))
	var cond: PackedStringArray = []
	var pain := b.pain()
	if pain > 5.0:
		cond.append(Data.t("win_cond_pain", [int(pain)]))
	if b.bleeding_rate() > 0.0:
		cond.append(Data.t("win_cond_bleeding"))
	if b.painkiller > 0.05:
		cond.append(Data.t("win_cond_painkiller"))
	if b.antibiotic_hours > 0.0:
		cond.append(Data.t("win_cond_antibiotic"))
	if b.sickness > 0.1:
		cond.append(Data.t("win_cond_sick"))
	if b.food_poison > 0.1:
		cond.append(Data.t("win_cond_poison"))
	if b.infected and b.zombie_infection > 0.25:
		cond.append(Data.t("win_cond_fever"))
	if b.has_fracture():
		cond.append(Data.t("win_cond_fracture"))
	cond.append(Data.t("win_cond_temp", [UIUtil.fmt_num(s.survival.body_temp)]))
	body.add_child(_label(" · ".join(cond), &"DimLabel", true))

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	body.add_child(h)
	var parts := GridContainer.new()
	parts.columns = 2
	parts.add_theme_constant_override("h_separation", 2)
	parts.add_theme_constant_override("v_separation", 1)
	h.add_child(parts)
	if _health_part == "" or not (_health_part in BodyHealth.PARTS):
		_health_part = _worst_part()
	for p: String in BodyHealth.PARTS:
		var ws: Array = b.wounds.get(p, [])
		var txt := Data.t("part_" + p)
		if ws.is_empty():
			txt += "  —"
		else:
			var kinds: PackedStringArray = []
			for w: Dictionary in ws:
				kinds.append(Data.t("wound_" + str(w.get("type", ""))))
			txt += "  " + ", ".join(kinds)
		var pb := _button(("▶ " if p == _health_part else "   ") + txt, func() -> void:
			_health_part = p
			_rebuild("health"))
		pb.tooltip_text = txt
		pb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pb.flat = true
		pb.clip_text = true
		pb.custom_minimum_size = Vector2(190.0, 0.0)
		if _part_bleeding(ws):
			pb.add_theme_color_override("font_color", UITheme.COL_ACCENT_HI)
		parts.add_child(pb)

	var det := _vbox(6)
	det.custom_minimum_size = Vector2(340.0, 0.0)
	h.add_child(det)
	det.add_child(_label(Data.t("part_" + _health_part), &"HeaderLabel"))
	var ws2: Array = b.wounds.get(_health_part, [])
	if ws2.is_empty():
		det.add_child(_label(Data.t("win_no_wounds"), &"DimLabel"))
	for w: Dictionary in ws2:
		det.add_child(_wound_panel(w))
	if not ws2.is_empty():
		det.add_child(UITheme.rule())
		det.add_child(_label(Data.t("win_treatments"), &"DimLabel"))
		var any := false
		for e: Dictionary in _medical_stock(WOUND_ACTIONS):
			var it: Dictionary = e["it"]
			var act := str(e["action"])
			if not game.interactions.can_treat(_health_part, act):
				continue
			any = true
			var part := _health_part
			det.add_child(_button(Data.t("win_apply_item", [Data.item_name(str(it["id"])), int(e["count"])]), func() -> void:
				game.interactions.use_medical(it, part)))
		if not any:
			det.add_child(_label(Data.t("win_no_treatment"), &"DimLabel", true))

	var pills := _medical_stock(PILL_ACTIONS)
	if not pills.is_empty():
		body.add_child(UITheme.rule())
		var flow := HFlowContainer.new()
		body.add_child(flow)
		for e: Dictionary in pills:
			var it2: Dictionary = e["it"]
			flow.add_child(_button(Data.t("win_take_item", [Data.item_name(str(it2["id"])), int(e["count"])]), func() -> void:
				game.interactions.use_medical(it2, "")))


func _wound_panel(w: Dictionary) -> Control:
	var pc := PanelContainer.new()
	pc.theme_type_variation = &"InsetPanel"
	var v := _vbox(2)
	pc.add_child(v)
	var kind := str(w.get("type", ""))
	var sev := float(w.get("sev", 0.5))
	var sev_key := "win_sev_low" if sev < 0.35 else ("win_sev_mid" if sev < 0.7 else "win_sev_high")
	v.add_child(_label("%s  (%s)" % [Data.t("wound_" + kind), Data.t(sev_key)]))
	var flags: PackedStringArray = []
	var bandaged := int(w.get("bandage", 0)) > 0
	if float(w.get("bleed", 0.0)) > 0.0 and not bandaged:
		flags.append(Data.t("win_w_bleeding"))
	if bandaged:
		flags.append(Data.t("win_w_bandage_dirty") if float(w.get("band_age", 0.0)) > BANDAGE_DIRTY_H else Data.t("win_w_bandaged"))
	if bool(w.get("disinf", false)):
		flags.append(Data.t("win_w_disinfected"))
	if float(w.get("infect", 0.0)) > 0.3:
		flags.append(Data.t("win_w_infected"))
	if bool(w.get("embedded", false)):
		flags.append(Data.t("win_w_embedded"))
	if bool(w.get("splint", false)):
		flags.append(Data.t("win_w_splinted"))
	if bool(w.get("suture", false)):
		flags.append(Data.t("win_w_sutured"))
	flags.append(Data.t("win_w_heal", [int(ceil(float(w.get("heal", 0.0))))]))
	v.add_child(_label(" · ".join(flags), &"DimLabel", true))
	return pc


func _part_bleeding(ws: Array) -> bool:
	for w: Dictionary in ws:
		if float(w.get("bleed", 0.0)) > 0.0 and int(w.get("bandage", 0)) == 0:
			return true
	return false


func _worst_part() -> String:
	var b := game.survivor.body
	var best := BodyHealth.PARTS[2] as String
	var best_score := -1.0
	for p: String in BodyHealth.PARTS:
		var sc := 0.0
		for w: Dictionary in b.wounds.get(p, []):
			sc += float(w.get("sev", 0.0)) + (2.0 if _part_bleeding([w]) else 0.0)
		if sc > best_score:
			best_score = sc
			best = p
	return best


## Distinct medical items the survivor carries whose action is in [param actions]:
## [{it, action, count}].
func _medical_stock(actions: Array) -> Array:
	var out: Array = []
	var seen := {}
	for inv in game.survivor.inventories():
		for it: Dictionary in (inv as Inventory).items:
			var id := str(it.get("id", ""))
			var act := str(Data.item(id).get("medical", {}).get("action", ""))
			if act == "" or not (act in actions) or seen.has(id):
				continue
			seen[id] = true
			out.append({"it": it, "action": act, "count": game.survivor.count_item(id)})
	return out


# --- Skills ----------------------------------------------------------------

func _build_skills(body: Control) -> void:
	var s := game.survivor
	var prof := UIUtil.profession_name(str(s.profile.get("profession", "")))
	body.add_child(_label("%s — %s" % [str(s.profile.get("name", "")), prof]))
	var traits: PackedStringArray = []
	for tid: Variant in s.profile.get("traits", []):
		traits.append(Data.l(Data.traits_by_id.get(str(tid), {}).get("name", str(tid))))
	if not traits.is_empty():
		body.add_child(_label(Data.t("win_traits", [", ".join(traits)]), &"DimLabel", true))
	body.add_child(UITheme.rule())
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 4)
	body.add_child(grid)
	for k: String in Skills.IDS:
		var lvl := s.skills.level(k)
		grid.add_child(_label(UIUtil.skill_name(k)))
		var dots := ""
		for i in Skills.MAX_LEVEL:
			dots += "■" if i < lvl else "□"
		grid.add_child(_label(dots, &"AccentLabel" if lvl > 0 else &"DimLabel"))
		grid.add_child(_bar(s.skills.progress(k), 1.0, 110.0))
		var mult := s.skills.xp_multiplier(k)
		var ml := _label("×" + UIUtil.fmt_num(mult, 2) if absf(mult - 1.0) > 0.01 else "", &"SmallLabel")
		if s.skills.book_boost.has(k):
			ml.text += " " + Data.t("win_book_boost")
		grid.add_child(ml)
	body.add_child(UITheme.rule())
	var st := s.stats
	body.add_child(_label(Data.t("win_stats_line", [game.clock.days_survived_int(), int(st.get("kills", 0)),
		UIUtil.fmt_num(float(st.get("distance", 0.0)) / 1000.0, 2), int(st.get("crafted", 0)), int(st.get("built", 0))]), &"DimLabel", true))


# --- Crafting --------------------------------------------------------------

func _build_crafting(body: Control) -> void:
	var cats: Array = [""]
	for r: Dictionary in Data.recipes:
		var c := str(r.get("category", ""))
		if not (c in cats):
			cats.append(c)
	var bar := HBoxContainer.new()
	body.add_child(bar)
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	for i in cats.size():
		var c: String = cats[i]
		ob.add_item(Data.t("win_all") if c == "" else Data.t("rcat_" + c), i)
		if c == _craft_filter:
			ob.select(i)
	ob.item_selected.connect(func(i: int) -> void:
		_craft_filter = str(cats[i])
		_craft_sel = ""
		_rebuild("crafting"))
	bar.add_child(ob)
	var cb := CheckBox.new()
	cb.text = Data.t("win_only_available")
	cb.focus_mode = Control.FOCUS_NONE
	cb.button_pressed = _craft_only_ok
	cb.toggled.connect(func(on: bool) -> void:
		_craft_only_ok = on
		_rebuild("crafting"))
	bar.add_child(cb)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	body.add_child(h)
	var lst := ItemList.new()
	lst.focus_mode = Control.FOCUS_NONE
	lst.custom_minimum_size = Vector2(300.0, 400.0)
	_fit_to_content(lst, 400.0)
	h.add_child(lst)
	var shown: Array = []
	for r: Dictionary in Data.recipes:
		if _craft_filter != "" and str(r.get("category", "")) != _craft_filter:
			continue
		var ok := bool(Crafting.check(game, r, 1.0, _craft_prop)["ok"])
		if _craft_only_ok and not ok:
			continue
		shown.append([r, ok])
	shown.sort_custom(func(a: Array, b: Array) -> bool:
		if a[1] != b[1]:
			return bool(a[1])
		return Data.l((a[0] as Dictionary).get("name", "")) < Data.l((b[0] as Dictionary).get("name", "")))
	for e: Array in shown:
		var r: Dictionary = e[0]
		var idx := lst.add_item(("✓ " if e[1] else "   ") + Data.l(r.get("name", r.get("id", ""))))
		lst.set_item_metadata(idx, str(r["id"]))
		if not bool(e[1]):
			lst.set_item_custom_fg_color(idx, UITheme.COL_TEXT_DIM)
		if str(r["id"]) == _craft_sel:
			lst.select(idx)
	if _craft_sel == "" and not shown.is_empty():
		_craft_sel = str((shown[0][0] as Dictionary)["id"])
		lst.select(0)
	lst.item_selected.connect(func(i: int) -> void:
		_craft_sel = str(lst.get_item_metadata(i))
		_rebuild("crafting"))
	var det := _vbox(4)
	det.custom_minimum_size = Vector2(380.0, 0.0)
	h.add_child(det)
	var rec: Dictionary = Data.recipes_by_id.get(_craft_sel, {})
	if rec.is_empty():
		det.add_child(_label(Data.t("win_no_recipes"), &"DimLabel"))
		return
	_requirements(det, rec, 1.0, _craft_prop)
	var outs: PackedStringArray = []
	for o: Dictionary in rec.get("outputs", []):
		outs.append("%s ×%d" % [Data.item_name(str(o.get("id", ""))), int(o.get("count", 1))])
	det.add_child(_label(Data.t("win_result", [", ".join(outs)]), &"", true))
	var chk := Crafting.check(game, rec, 1.0, _craft_prop)
	det.add_child(_button(Data.t("win_craft"), func() -> void:
		Crafting.craft(game, rec, _craft_prop), not bool(chk["ok"])))


## Shared requirement listing for recipes and buildables.
func _requirements(det: Control, r: Dictionary, cost_mult: float, station_prop: String) -> void:
	var s := game.survivor
	det.add_child(_label(Data.l(r.get("name", r.get("id", ""))), &"HeaderLabel"))
	var desc := Data.l(r.get("desc", ""))
	if desc != "":
		det.add_child(_label(desc, &"DimLabel", true))
	det.add_child(_label(Data.t("win_inputs"), &"DimLabel"))
	for e: Dictionary in r.get("inputs", []):
		var need := ceili(float(e.get("count", 1)) * cost_mult)
		var have := Crafting.have_input(s, e)
		var nm := Data.item_name(str(e["id"])) if e.has("id") else Data.t("tag_" + str(e.get("tag", "")))
		var l := _label("  %s  %d/%d" % [nm, mini(have, need), need])
		if have < need:
			l.theme_type_variation = &"AccentLabel"
		det.add_child(l)
	var tools: Array = r.get("tools", [])
	if not tools.is_empty():
		var tl: PackedStringArray = []
		var missing := false
		for t: Variant in tools:
			tl.append(Data.t("tag_" + str(t)))
			if not s.has_tag(str(t)) and not (str(t) == "sharp" and s.has_tag("knife")):
				missing = true
		var l2 := _label(Data.t("win_tools", [", ".join(tl)]), &"AccentLabel" if missing else &"", true)
		det.add_child(l2)
	var sk: Dictionary = r.get("skills", {})
	for k: String in sk.keys():
		if int(sk[k]) <= 0:
			continue
		var l3 := _label(Data.t("win_skill_req", [UIUtil.skill_name(k), int(sk[k])]))
		if s.skills.level(k) < int(sk[k]):
			l3.theme_type_variation = &"AccentLabel"
		det.add_child(l3)
	var st := str(r.get("station", ""))
	if st != "":
		var l4 := _label(Data.t("win_station", [Data.t("station_" + st)]))
		if not Crafting.station_near(game, st, station_prop):
			l4.theme_type_variation = &"AccentLabel"
		det.add_child(l4)
	det.add_child(_label(Data.t("win_minutes", [int(r.get("minutes", 10))]), &"DimLabel"))


# --- Build -----------------------------------------------------------------

func _build_build(body: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	body.add_child(h)
	var lst := ItemList.new()
	lst.focus_mode = Control.FOCUS_NONE
	lst.custom_minimum_size = Vector2(300.0, 420.0)
	_fit_to_content(lst, 420.0)
	h.add_child(lst)
	var mult := BuildSystem.cost_mult(game)
	var cats: Array = []
	for bd: Dictionary in Data.buildables:
		var c := str(bd.get("category", ""))
		if not (c in cats):
			cats.append(c)
	for c: String in cats:
		var hi := lst.add_item(Data.t("bcat_" + c))
		lst.set_item_selectable(hi, false)
		lst.set_item_custom_fg_color(hi, UITheme.COL_TEXT_DIM)
		for bd: Dictionary in Data.buildables:
			if str(bd.get("category", "")) != c:
				continue
			var ok := bool(Crafting.check(game, bd, mult)["ok"])
			var idx := lst.add_item(("  ✓ " if ok else "     ") + Data.l(bd.get("name", bd.get("id", ""))))
			lst.set_item_metadata(idx, str(bd["id"]))
			if not ok:
				lst.set_item_custom_fg_color(idx, UITheme.COL_TEXT_DIM)
			if str(bd["id"]) == _build_sel:
				lst.select(idx)
	lst.item_selected.connect(func(i: int) -> void:
		var m: Variant = lst.get_item_metadata(i)
		if m != null:
			_build_sel = str(m)
			_rebuild("build"))
	var det := _vbox(4)
	det.custom_minimum_size = Vector2(380.0, 0.0)
	h.add_child(det)
	var b: Dictionary = Data.buildables_by_id.get(_build_sel, {})
	if b.is_empty():
		det.add_child(_label(Data.t("win_build_pick"), &"DimLabel", true))
		return
	_requirements(det, b, mult, "")
	if b.has("hp"):
		det.add_child(_label(Data.t("win_build_hp", [int(b["hp"])]), &"DimLabel"))
	var chk := Crafting.check(game, b, mult)
	det.add_child(_button(Data.t("win_build_place"), func() -> void:
		BuildSystem.begin_place(game, _build_sel), not bool(chk["ok"])))
	det.add_child(_label(Data.t("win_build_help"), &"SmallLabel", true))


# --- Catalog -----------------------------------------------------------------

## Shows item [param id] in the catalog, remembering the one shown before.
func _cat_go(id: String, rebuild: bool = true) -> void:
	if id == _cat_sel or not Data.items.has(id):
		return
	if _cat_sel != "":
		_cat_back.append(_cat_sel)
		if _cat_back.size() > 40:
			_cat_back.pop_front()
	_cat_sel = id
	if rebuild:
		_rebuild("catalog")


func _build_catalog(body: Control) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	body.add_child(bar)
	var q := LineEdit.new()
	q.placeholder_text = Data.t("cat_search_hint")
	q.text = _cat_query
	q.clear_button_enabled = true
	q.custom_minimum_size = Vector2(280.0, 0.0)
	bar.add_child(q)
	var cats := Catalog.categories()
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.add_item(Data.t("win_all"), 0)
	for i in cats.size():
		ob.add_item(Data.t("icat_" + cats[i]), i + 1)
		if cats[i] == _cat_filter:
			ob.select(i + 1)
	bar.add_child(ob)
	var count := _label("", &"DimLabel")
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(count)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	body.add_child(h)
	var lst := ItemList.new()
	lst.focus_mode = Control.FOCUS_NONE
	lst.custom_minimum_size = Vector2(300.0, 470.0)
	_fit_to_content(lst, 470.0)
	lst.fixed_icon_size = Vector2i(24, 24)
	h.add_child(lst)
	var fill := func() -> void:
		lst.clear()
		var ids := Catalog.search(_cat_query, _cat_filter)
		for id: String in ids:
			var idx := lst.add_item(Data.item_name(id), Data.item_icon(id))
			lst.set_item_metadata(idx, id)
			if id == _cat_sel:
				lst.select(idx)
				lst.call_deferred("ensure_current_is_visible")
		count.text = Data.t("cat_count", [ids.size()])
	fill.call()
	q.text_changed.connect(func(t: String) -> void:
		_cat_query = t
		fill.call())
	q.text_submitted.connect(func(_t: String) -> void:
		if lst.item_count > 0:
			_cat_go(str(lst.get_item_metadata(0))))
	ob.item_selected.connect(func(i: int) -> void:
		_cat_filter = "" if i == 0 else cats[i - 1]
		fill.call())
	lst.item_selected.connect(func(i: int) -> void:
		_cat_go(str(lst.get_item_metadata(i))))

	var sc := _scroll(Vector2(500.0, 470.0))
	h.add_child(sc)
	var det := _vbox(6)
	sc.add_child(det)
	if not Data.items.has(_cat_sel):
		det.add_child(_label(Data.t("cat_pick"), &"DimLabel", true))
		return
	_cat_page(det, _cat_sel)


## The page of one item: header, stats, how to get it and what it is for.
func _cat_page(det: VBoxContainer, id: String) -> void:
	var def := Data.item(id)
	var s := game.survivor
	if not _cat_back.is_empty():
		var back := _button(Data.t("cat_back", [Data.item_name(_cat_back.back())]), func() -> void:
			_cat_sel = _cat_back.pop_back()
			_rebuild("catalog"))
		back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		det.add_child(back)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	det.add_child(top)
	top.add_child(_icon_rect(id, 48.0))
	var tv := _vbox(2)
	top.add_child(tv)
	tv.add_child(_label(Data.item_name(id), &"HeaderLabel"))
	var info := "%s · %s" % [Data.t("icat_" + str(def.get("category", "misc"))),
		Data.t("win_weight", [UIUtil.fmt_num(float(def.get("weight", 0.0)), 2)])]
	var have := s.count_item(id)
	if have > 0:
		info += " · " + Data.t("cat_have", [have])
	tv.add_child(_label(info, &"DimLabel"))
	var desc := Data.l(def.get("desc", ""))
	if desc != "":
		det.add_child(_label(desc, &"", true))
	for line: String in _cat_stats(def):
		det.add_child(_label(line, &"DimLabel", true))

	det.add_child(_cat_heading(Data.t("cat_how")))
	var places: Array[Dictionary] = []
	var any := false
	for src: Dictionary in Catalog.sources(id):
		any = true
		match str(src["kind"]):
			"recipe":
				det.add_child(_cat_recipe(Data.recipes_by_id.get(str(src["id"]), {}), false))
			"harvest":
				det.add_child(_cat_link(Data.t("cat_harvest", [Data.item_name(str(src["id"]))]), str(src["id"])))
			"harvest_seed":
				det.add_child(_cat_link(Data.t("cat_harvest_seed", [Data.item_name(str(src["id"]))]), str(src["id"])))
			"method":
				var m: Dictionary = Data.catalog.get("methods", {}).get(str(src["id"]), {})
				det.add_child(_label("•  " + Data.l(m), &"", true))
			"place":
				places.append(src)
	if not places.is_empty():
		det.add_child(_label(Data.t("cat_where"), &"DimLabel"))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 18)
		det.add_child(grid)
		for p: Dictionary in places:
			var pd: Dictionary = Data.catalog.get("places", {}).get(str(p["id"]), {})
			grid.add_child(_label("•  " + Data.l(pd.get("name", p["id"]))))
			var r := _label(Data.t("rarity_" + str(p["rarity"])), &"DimLabel")
			r.tooltip_text = Data.t("cat_chance", [int(round(float(p["chance"]) * 100.0))])
			r.mouse_filter = Control.MOUSE_FILTER_PASS
			grid.add_child(r)
	if not any:
		det.add_child(_label(Data.t("cat_no_source"), &"DimLabel", true))

	det.add_child(_cat_heading(Data.t("cat_uses")))
	var uses := Catalog.uses(id)
	for u: Dictionary in uses:
		var uid := str(u["id"])
		match str(u["kind"]):
			"input", "tool":
				var r: Dictionary = Data.recipes_by_id.get(uid, {})
				var key := "cat_use_input" if u["kind"] == "input" else "cat_use_tool"
				var outs: Array = r.get("outputs", [])
				var target := str((outs[0] as Dictionary).get("id", "")) if not outs.is_empty() else ""
				det.add_child(_cat_link(Data.t(key, [Data.l(r.get("name", uid))]), target))
			"build_input", "build_tool":
				var b: Dictionary = Data.buildables_by_id.get(uid, {})
				var bkey := "cat_use_build" if u["kind"] == "build_input" else "cat_use_build_tool"
				det.add_child(_cat_action(Data.t(bkey, [Data.l(b.get("name", uid))]), func() -> void: open_buildable(uid)))
			"plant":
				det.add_child(_cat_link(Data.t("cat_use_plant", [Data.item_name(uid)]), uid))
			"fires":
				det.add_child(_cat_link(Data.t("cat_use_fires", [Data.item_name(uid)]), uid))
			"ammo_for":
				det.add_child(_cat_link(Data.t("cat_use_ammo", [Data.item_name(uid)]), uid))
			"tag":
				var tu: Dictionary = Data.catalog.get("tag_uses", {}).get(uid, {})
				det.add_child(_label("•  " + Data.l(tu), &"", true))
	if uses.is_empty():
		det.add_child(_label(Data.t("cat_no_use"), &"DimLabel", true))


## Weapon and food numbers for the item page.
func _cat_stats(def: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	if def.has("melee"):
		var m: Dictionary = def["melee"]
		out.append(Data.t("win_melee_stats", [UIUtil.fmt_num(float(m.get("damage", 0.0))),
			UIUtil.fmt_num(float(m.get("range", 0.0))), UIUtil.fmt_num(float(m.get("speed", m.get("rate", 1.0))))]))
	if def.has("firearm"):
		var f: Dictionary = def["firearm"]
		out.append(Data.t("cat_gun_stats", [UIUtil.fmt_num(float(f.get("damage", 0.0))), int(f.get("range", 0)),
			int(f.get("mag", 0))]))
	if def.has("food"):
		var fd: Dictionary = def["food"]
		out.append(Data.t("win_food_stats", [int(fd.get("hunger", 0)), int(fd.get("calories", 0))]))
	return out


func _cat_heading(text: String) -> Control:
	var v := _vbox(2)
	v.add_child(HSeparator.new())
	v.add_child(_label(text, &"HeaderLabel"))
	return v


## A flat clickable line that opens item [param id] in the catalog.
func _cat_link(text: String, id: String) -> Button:
	return _cat_action(text, func() -> void: _cat_go(id), not Data.items.has(id))


func _cat_action(text: String, fn: Callable, disabled: bool = false) -> Button:
	var b := _button("•  " + text, fn, disabled)
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return b


## Clickable ingredient or tool chip: icon, name and have/need, green when
## the survivor has enough. A tag opens its first item; the tooltip lists all.
func _cat_chip(entry: Dictionary, need: int, is_tool: bool) -> Button:
	var s := game.survivor
	var ids := Catalog.items_for(entry)
	var have := 0
	var label := ""
	if entry.has("id"):
		have = s.count_item(str(entry["id"]))
		label = Data.item_name(str(entry["id"]))
	else:
		var tag := str(entry.get("tag", ""))
		have = s.count_tag(tag) if not is_tool else (1 if s.has_tag(tag) or (tag == "sharp" and s.has_tag("knife")) else 0)
		label = Data.t("tag_" + tag)
	var text := label if is_tool else "%s  %d/%d" % [label, mini(have, need), need]
	var b := _button(text, func() -> void:
		if not ids.is_empty():
			_cat_go(ids[0]))
	b.icon = Data.item_icon(ids[0]) if not ids.is_empty() else null
	b.expand_icon = false
	b.add_theme_constant_override("icon_max_width", 20)
	b.add_theme_color_override("font_color", UITheme.COL_GOOD if have >= need else UITheme.COL_ACCENT_HI)
	if ids.size() > 1:
		var names: PackedStringArray = []
		for i: String in ids:
			names.append(Data.item_name(i))
		b.tooltip_text = Data.t("cat_any_of", [", ".join(names)])
	return b


## A recipe (or buildable when [param build]) as a card: ingredients and
## tools as clickable chips, skills, station and time, pin and open buttons.
func _cat_recipe(r: Dictionary, build: bool) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = &"InsetPanel"
	var v := _vbox(4)
	card.add_child(v)
	if r.is_empty():
		return card
	var s := game.survivor
	var rid := str(r["id"])
	var pin_key := ("b:" if build else "r:") + rid
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := _label(Data.l(r.get("name", rid)))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var pinned := s.pinned == pin_key
	head.add_child(_button(Data.t("cat_unpin") if pinned else Data.t("cat_pin"), func() -> void:
		s.pinned = "" if pinned else pin_key
		_rebuild("catalog")))
	head.add_child(_button(Data.t("cat_open_build") if build else Data.t("cat_open_craft"), func() -> void:
		if build:
			open_buildable(rid)
		else:
			open_recipe(rid)))
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 4)
	chips.add_theme_constant_override("v_separation", 4)
	v.add_child(chips)
	for e: Dictionary in r.get("inputs", []):
		chips.add_child(_cat_chip(e, int(e.get("count", 1)), false))
	for t: Variant in r.get("tools", []):
		chips.add_child(_cat_chip({"tag": str(t)}, 1, true))
	var extra: PackedStringArray = []
	var sk: Dictionary = r.get("skills", {})
	for k: String in sk.keys():
		if int(sk[k]) > 0:
			extra.append("%s %d" % [UIUtil.skill_name(k), int(sk[k])])
	var st := str(r.get("station", ""))
	if st != "":
		extra.append(Data.t("station_" + st))
	extra.append(Data.t("win_minutes", [int(r.get("minutes", 10))]))
	var outs: PackedStringArray = []
	for o: Dictionary in r.get("outputs", []):
		outs.append("%s ×%d" % [Data.item_name(str(o.get("id", ""))), int(o.get("count", 1))])
	if not outs.is_empty():
		extra.append(Data.t("cat_makes", [", ".join(outs)]))
	v.add_child(_label("  ·  ".join(extra), &"DimLabel", true))
	return card

# --- Map -------------------------------------------------------------------

func _build_map(body: Control) -> void:
	_map_follow = true
	_map_center = game.map_pos()
	_refresh_map_tiles()
	_map_canvas = Control.new()
	_map_canvas.custom_minimum_size = Vector2(860.0, 520.0)
	_map_canvas.set_meta("grow", MAP_MIN_RESIZED)
	_map_canvas.clip_contents = true
	_map_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_canvas.draw.connect(_draw_map)
	_map_canvas.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			var mb := e as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_map_zoom = minf(_map_zoom * 1.25, MAP_ZOOM_MAX)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_map_zoom = maxf(_map_zoom / 1.25, MAP_ZOOM_MIN)
			elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.double_click:
				_map_follow = true
				_map_center = game.map_pos()
			_map_canvas.queue_redraw()
			_map_canvas.accept_event()
		elif e is InputEventMouseMotion and ((e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_map_follow = false
			_map_center -= (e as InputEventMouseMotion).relative / _map_zoom
			_map_canvas.queue_redraw()
			_map_canvas.accept_event())
	body.add_child(_map_canvas)
	var help := _label(Data.t("win_map_help"), &"SmallLabel")
	# wraps instead of holding the window wide when the player narrows it
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = MAP_MIN_RESIZED.x
	body.add_child(help)


## Rebuilds the 64 x 64 textures of explored sectors that changed since the
## map was last opened (each pixel is one tile).
## With [param full] (when the map opens) loaded sectors are redrawn even if
## their fog did not change, to pick up world changes; while the map stays
## open only sectors with new fog are redrawn, at most [param budget] of them.
func _refresh_map_tiles(full: bool = true, budget: int = 1 << 30) -> void:
	var w := game.world
	var colors := PackedByteArray()
	for c: Color in MAP_CLASS_COLORS:
		colors.append_array(PackedByteArray([c.r8, c.g8, c.b8]))
	var unknown := PackedByteArray([MAP_UNKNOWN.r8, MAP_UNKNOWN.g8, MAP_UNKNOWN.b8])
	for k: Vector2i in w.explored.keys():
		if budget <= 0:
			break
		var ex: PackedByteArray = w.explored[k]
		var sig := hash(ex)
		var loaded := w.is_sector_loaded(k)
		if _map_tiles.has(k) and int(_map_tiles[k][1]) == sig and not (full and loaded):
			continue
		budget -= 1
		if loaded:
			w._update_map_pixels(w.sectors[k])
		var px: PackedByteArray = w.map_pixels.get(k, PackedByteArray())
		if px.size() != WorldData.SECTOR_TILES:
			continue
		var rgb := PackedByteArray()
		rgb.resize(WorldData.SECTOR_TILES * 3)
		for i in WorldData.SECTOR_TILES:
			var o := i * 3
			if ex[i] == 0:
				rgb[o] = unknown[0]
				rgb[o + 1] = unknown[1]
				rgb[o + 2] = unknown[2]
			else:
				var ci := int(px[i]) * 3
				rgb[o] = colors[ci]
				rgb[o + 1] = colors[ci + 1]
				rgb[o + 2] = colors[ci + 2]
		var img := Image.create_from_data(WorldData.SECTOR, WorldData.SECTOR, false, Image.FORMAT_RGB8, rgb)
		_map_tiles[k] = [ImageTexture.create_from_image(img), sig]


func _draw_map() -> void:
	var cs := _map_canvas.size
	var w := game.world
	var sc := _map_zoom
	var origin := cs * 0.5 - _map_center * sc
	_map_canvas.draw_rect(Rect2(Vector2.ZERO, cs), MAP_UNKNOWN)
	var view := Rect2(-origin / sc, cs / sc)
	for k: Vector2i in _map_tiles.keys():
		var r := Rect2(Vector2(k * WorldData.SECTOR), Vector2(WorldData.SECTOR, WorldData.SECTOR))
		if not view.intersects(r):
			continue
		_map_canvas.draw_texture_rect(_map_tiles[k][0], Rect2(origin + r.position * sc, r.size * sc), false)
	# Vehicles the player has seen (explored tiles only).
	for v: Dictionary in w.vehicles:
		var vp := Vector2(float(v.get("x", 0.0)), float(v.get("y", 0.0)))
		if w.is_explored(int(vp.x), int(vp.y)):
			_map_canvas.draw_rect(Rect2(origin + vp * sc - Vector2(2, 2), Vector2(4, 4)), Color("8a8f96"))
	var font := _root.get_theme_default_font()
	_draw_map_markers(origin, sc, cs, font)
	var pp := game.map_pos()
	var ppx := origin + pp * sc
	var fwd: Vector2 = game.player.facing.normalized()
	_map_canvas.draw_circle(ppx, maxf(sc * 1.2, 4.0), MAP_PLAYER)
	_map_canvas.draw_line(ppx, ppx + fwd * maxf(sc * 3.0, 10.0), MAP_PLAYER, 2.0)
	# Scale bar: 100 m.
	var bar := 100.0 * sc
	_map_canvas.draw_line(Vector2(16.0, cs.y - 14.0), Vector2(16.0 + bar, cs.y - 14.0), UITheme.COL_TEXT, 2.0)
	_map_canvas.draw_string(font, Vector2(16.0, cs.y - 20.0), "100 m", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.COL_TEXT)
	_map_canvas.draw_string(font, Vector2(cs.x - 28.0, 22.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UITheme.COL_TEXT)
	_map_canvas.draw_line(Vector2(cs.x - 23.0, 28.0), Vector2(cs.x - 23.0, 44.0), UITheme.COL_TEXT, 1.0)


## Safe zones (always known) and military bases (the one near town, and any
## other once the player has been there): a marker when on screen, an arrow
## on the border with the distance otherwise.
func _draw_map_markers(origin: Vector2, sc: float, cs: Vector2, font: Font) -> void:
	var pp := game.map_pos()
	# The story map is its own valley: no open-world safe zones, bases or regions.
	if game.story == null:
		_draw_open_world_markers(origin, sc, cs, font, pp)
	_draw_player_markers(origin, sc, cs, font, pp)


## Safe zones, military bases, bairros and beaches of the open world.
func _draw_open_world_markers(origin: Vector2, sc: float, cs: Vector2, font: Font, pp: Vector2) -> void:
	for i in SectorGen.SAFE_ZONE_BLOCKS.size():
		var b: Vector2i = SectorGen.SAFE_ZONE_BLOCKS[i]
		var block := Rect2(origin + Vector2(b * WorldData.SECTOR) * sc, Vector2(WorldData.SECTOR, WorldData.SECTOR) * 2.0 * sc)
		_map_canvas.draw_rect(block, MAP_SAFE, false, 2.0)
		_draw_map_marker(SectorGen.safe_zone_center(i), Data.t("map_safe_zone"), MAP_SAFE, origin, sc, cs, font, pp)
	if _map_military_seed != game.world_seed:
		_map_military = SectorGen.military_sites(game.world_seed)
		_map_military_seed = game.world_seed
	for k: Vector2i in _map_military:
		if k != SectorGen.MILITARY_NEAR_TOWN and not game.world.explored.has(k) and not game.survivor.knows_map:
			continue
		var c := Vector2(k * WorldData.SECTOR) + Vector2(WorldData.SECTOR, WorldData.SECTOR) * 0.5
		_draw_map_marker(c, Data.t("map_military"), MAP_MILITARY, origin, sc, cs, font, pp)
	# Brazilian regions: the first bairro and the two beaches always; the
	# other bairros once explored (or with the city map), and only when on
	# screen, so their arrows do not crowd the border.
	if _map_bairros_seed != game.world_seed:
		_map_bairros = BrRegions.all_bairros(game.world_seed)
		_map_bairros_seed = game.world_seed
	for o: Vector2i in _map_bairros:
		var bc := BrRegions.bairro_center(o)
		if o != BrRegions.FIRST:
			if not _map_inner(cs).has_point(origin + bc * sc):
				continue
			if not game.survivor.knows_map and not _bairro_explored(o):
				continue
		_draw_map_marker(bc, BrRegions.bairro_name(o, game.world_seed), MAP_BAIRRO, origin, sc, cs, font, pp)
	for i in BrRegions.ORLAS.size():
		_draw_map_marker(BrRegions.orla_center(i), BrRegions.ORLA_NAMES[i], MAP_ORLA, origin, sc, cs, font, pp)



## The player's own map marks, spawn bed and death skull.
func _draw_player_markers(origin: Vector2, sc: float, cs: Vector2, font: Font, pp: Vector2) -> void:
	if game.story != null:
		var goal := game.story.marker_pos()
		if is_finite(goal.x) and is_finite(goal.y):
			_draw_map_marker(goal, Data.t("story_ui_objective_map"), MAP_MARK, origin, sc, cs, font, pp)
	for m: Array in game.survivor.marks:
		_draw_map_marker(Vector2(float(m[0]), float(m[1])), Data.t("map_mark"), MAP_MARK, origin, sc, cs, font, pp)
	if Respawn.enabled(game.options):
		var bed: Dictionary = game.survivor.spawn_bed
		if bed.has("map"):
			_draw_map_marker(Vector2(float(bed["map"][0]), float(bed["map"][1])), Data.t("map_spawn_bed"), MAP_BED, origin, sc, cs, font, pp)
		var ds: Dictionary = game.survivor.death_spot
		if ds.has("map"):
			_draw_map_skull(Vector2(float(ds["map"][0]), float(ds["map"][1])), origin, sc, cs)


func _draw_map_marker(p: Vector2, label: String, col: Color, origin: Vector2, sc: float, cs: Vector2, font: Font, from: Vector2) -> void:
	var text := Data.t("map_distance", [label, "%.1f" % (from.distance_to(p) / 1000.0)])
	var sp := origin + p * sc
	var inner := _map_inner(cs)
	if inner.has_point(sp):
		var box := Rect2(sp - Vector2(6.0, 6.0), Vector2(12.0, 12.0))
		_map_canvas.draw_rect(box, col)
		_map_canvas.draw_rect(box, Color(0.0, 0.0, 0.0, 0.8), false, 1.5)
		_map_canvas.draw_string_outline(font, sp + Vector2(10.0, 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0.0, 0.0, 0.0, 0.85))
		_map_canvas.draw_string(font, sp + Vector2(10.0, 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		return
	# Off screen: an arrow on the border pointing at it.
	var arrow := _map_edge_arrow(sp, inner, col)
	var tip: Vector2 = arrow[0]
	var dir: Vector2 = arrow[1]
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	# Label centred behind the arrow, far enough back not to touch it.
	var lc := tip - dir * (22.0 + tw * 0.5 * absf(dir.x) + 8.0 * absf(dir.y))
	var lp := lc - Vector2(tw * 0.5, -4.0)
	lp.x = clampf(lp.x, 4.0, cs.x - tw - 4.0)
	lp.y = clampf(lp.y, 14.0, cs.y - 6.0)
	_map_canvas.draw_string_outline(font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(0.0, 0.0, 0.0, 0.85))
	_map_canvas.draw_string(font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)


## Part of the map canvas of size [param cs] where markers are drawn: clear
## of the north arrow (top right) and the scale bar (bottom left).
func _map_inner(cs: Vector2) -> Rect2:
	return Rect2(Vector2(16.0, 52.0), cs - Vector2(32.0, 88.0))


## True when the player has explored any sector of the bairro at [param o].
func _bairro_explored(o: Vector2i) -> bool:
	for y in range(o.y, o.y + BrRegions.SIZE):
		for x in range(o.x, o.x + BrRegions.SIZE):
			if game.world.explored.has(Vector2i(x, y)):
				return true
	return false


## Draws an arrow on the border of [param inner] pointing at the off-screen
## map point [param sp]; returns [tip, direction].
func _map_edge_arrow(sp: Vector2, inner: Rect2, col: Color) -> Array:
	var c := inner.get_center()
	var d := sp - c
	var t := INF
	if absf(d.x) > 0.001:
		t = minf(t, inner.size.x * 0.5 / absf(d.x))
	if absf(d.y) > 0.001:
		t = minf(t, inner.size.y * 0.5 / absf(d.y))
	var tip := c + d * t
	var dir := d.normalized()
	var base := tip - dir * 14.0
	var side := Vector2(-dir.y, dir.x) * 7.0
	_map_canvas.draw_colored_polygon(PackedVector2Array([tip, base + side, base - side]), col)
	return [tip, dir]


## The death spot: a skull, with no text (off screen, a red arrow on the
## border with the skull behind it).
func _draw_map_skull(p: Vector2, origin: Vector2, sc: float, cs: Vector2) -> void:
	var sp := origin + p * sc
	var inner := Rect2(Vector2(16.0, 52.0), cs - Vector2(32.0, 88.0))
	if inner.has_point(sp):
		_skull(sp, 9.0)
		return
	var arrow := _map_edge_arrow(sp, inner, MAP_DEATH)
	_skull((arrow[0] as Vector2) - (arrow[1] as Vector2) * 26.0, 7.0)


## A small skull centred on [param c], [param r] pixels wide at the cranium.
func _skull(c: Vector2, r: float) -> void:
	var ink := Color(0.05, 0.04, 0.04, 0.95)
	var head := c - Vector2(0.0, r * 0.25)
	var jaw := Rect2(c.x - r * 0.55, c.y + r * 0.3, r * 1.1, r * 0.75)
	# Dark outline first, so it reads on any map colour.
	_map_canvas.draw_circle(head, r + 1.5, ink)
	_map_canvas.draw_rect(jaw.grow(1.5), ink)
	_map_canvas.draw_circle(head, r, MAP_SKULL)
	_map_canvas.draw_rect(jaw, MAP_SKULL)
	# Eye sockets, nose and teeth.
	for sx: float in [-1.0, 1.0]:
		_map_canvas.draw_circle(head + Vector2(sx * r * 0.42, r * 0.12), r * 0.3, ink)
	var nose := head + Vector2(0.0, r * 0.62)
	_map_canvas.draw_colored_polygon(PackedVector2Array([nose - Vector2(0.0, r * 0.22),
		nose + Vector2(r * 0.16, r * 0.12), nose + Vector2(-r * 0.16, r * 0.12)]), ink)
	for i in 3:
		var x := jaw.position.x + jaw.size.x * (0.25 + 0.25 * i)
		_map_canvas.draw_line(Vector2(x, jaw.position.y + 1.0), Vector2(x, jaw.end.y - 0.5), ink, 1.0)


# --- Journal ---------------------------------------------------------------

func _build_journal(body: Control) -> void:
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	# The story mode keeps its own pages: the clues found and the cure plan.
	var tab_list: Array = ["memories", "stats"]
	if game.story != null:
		tab_list = ["clues", "plan", "stats"]
		if _journal_tab == "memories":
			_journal_tab = "clues"
	for tab: String in tab_list:
		var tb := _button(Data.t("win_tab_" + tab), func() -> void:
			_journal_tab = tab
			_rebuild("journal"), _journal_tab == tab)
		tabs.add_child(tb)
	if _journal_tab == "stats":
		_build_journal_stats(body)
		return
	if _journal_tab == "clues":
		_build_journal_clues(body)
		return
	if _journal_tab == "plan":
		_build_journal_plan(body)
		return
	var known: Array = game.survivor.profile.get("memories", [])
	var total := Data.memory_fragments.size()
	body.add_child(_label(Data.t("win_memories_count", [known.size(), total]), &"DimLabel"))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	body.add_child(h)
	var lst := ItemList.new()
	lst.focus_mode = Control.FOCUS_NONE
	lst.custom_minimum_size = Vector2(300.0, 420.0)
	_fit_to_content(lst, 420.0)
	h.add_child(lst)
	for arc: Dictionary in Data.memory_arcs:
		var frags: Array = arc.get("fragments", [])
		var found := 0
		for f: Dictionary in frags:
			if str(f["id"]) in known:
				found += 1
		if found == 0:
			continue
		var hi := lst.add_item("%s  %d/%d" % [Data.l(arc.get("title", "")), found, frags.size()])
		lst.set_item_selectable(hi, false)
		lst.set_item_custom_fg_color(hi, UITheme.COL_ACCENT_HI if found == frags.size() else UITheme.COL_TEXT_DIM)
		var sorted := frags.duplicate()
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("order", 0)) < int(b.get("order", 0)))
		for f: Dictionary in sorted:
			var fid := str(f["id"])
			if fid in known:
				var idx := lst.add_item("   " + Data.l(f.get("title", fid)))
				lst.set_item_metadata(idx, fid)
				if fid == _journal_sel:
					lst.select(idx)
			else:
				var ui := lst.add_item("   " + Data.t("win_memory_unknown"))
				lst.set_item_selectable(ui, false)
				lst.set_item_custom_fg_color(ui, UITheme.COL_TEXT_DISABLED)
	lst.item_selected.connect(func(i: int) -> void:
		var m: Variant = lst.get_item_metadata(i)
		if m != null:
			_journal_sel = str(m)
			_rebuild("journal"))
	var sc := _scroll(Vector2(470.0, 420.0))
	h.add_child(sc)
	var det := _vbox(6)
	sc.add_child(det)
	var frag: Dictionary = Data.memory_fragments.get(_journal_sel, {})
	if frag.is_empty() or not (_journal_sel in known):
		det.add_child(_label(Data.t("win_memories_intro") if known.is_empty() else Data.t("win_memory_pick"), &"DimLabel", true))
		return
	det.add_child(_label(Data.l(frag.get("title", "")), &"HeaderLabel", true))
	det.add_child(_label(Data.t("mem_type_" + str(frag.get("type", "note"))), &"DimLabel"))
	var txt := _label(Data.l(frag.get("text", "")), &"", true)
	txt.custom_minimum_size = Vector2(440.0, 0.0)
	det.add_child(txt)


## Story mode: the clues found so far, chapter by chapter.
func _build_journal_clues(body: Control) -> void:
	var found: Array = game.story.state.clues
	var all_clues: Dictionary = StoryData.book().get("clues", {})
	body.add_child(_label(Data.t("win_clues_count", [found.size(), all_clues.size()]), &"DimLabel"))
	var sc := _scroll(Vector2(780.0, 420.0))
	body.add_child(sc)
	var box := _vbox(10)
	sc.add_child(box)
	if found.is_empty():
		box.add_child(_label(Data.t("win_clues_none"), &"DimLabel", true))
		return
	for cid: String in found:
		var c: Dictionary = all_clues.get(cid, {})
		box.add_child(_label(Data.t(str(c.get("title", cid))), &"HeaderLabel", true))
		var txt := _label(Data.t(str(c.get("text", ""))), &"", true)
		txt.custom_minimum_size = Vector2(740.0, 0.0)
		box.add_child(txt)


## Story mode: the four parts of the cure and how each stands (only once
## the player has learned about the cure, in chapter 4).
func _build_journal_plan(body: Control) -> void:
	var f: Dictionary = game.story.state.flags
	if not StoryLogic.truthy(f.get("knows_tr7", false)):
		body.add_child(_label(Data.t("win_plan_unknown"), &"DimLabel", true))
		return
	var plan := StoryLogic.cure_plan(f)
	var lab := str(plan["lab"])
	var rows := [
		["win_plan_formula", bool(plan["formula"]), "win_plan_formula_ok" if plan["formula"] else "win_plan_formula_no"],
		["win_plan_lab", lab != "", Data.t("win_plan_lab_ok", [Data.t("story_cast_" + lab)]) if lab != "" else "win_plan_lab_no"],
		["win_plan_drums", int(plan["drums"]) > 0, Data.t("win_plan_drums_n", [int(plan["drums"])])],
		["win_plan_street", bool(plan["street"]), "win_plan_street_ok" if plan["street"] else "win_plan_street_no"],
		["win_plan_vapor", bool(plan["vapor"]), "win_plan_vapor_ok" if plan["vapor"] else "win_plan_vapor_no"],
		["win_plan_deadline", str(plan["deadline"]) == "05:00", Data.t("win_plan_deadline_at", [str(plan["deadline"])])],
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	body.add_child(grid)
	for r: Array in rows:
		grid.add_child(_label(Data.t(str(r[0])), &"HeaderLabel"))
		var txt: String = Data.t(str(r[2]))
		var l := _label(("✔ " if r[1] else "✘ ") + txt, &"", true)
		l.add_theme_color_override("font_color", UITheme.COL_GOOD if r[1] else UITheme.COL_ACCENT_HI)
		l.custom_minimum_size = Vector2(520.0, 0.0)
		grid.add_child(l)
	var verdict := "win_plan_possible" if bool(plan["can_dose"]) else "win_plan_missing"
	body.add_child(_label(Data.t(verdict), &"DimLabel", true))


func _build_journal_stats(body: Control) -> void:
	var s := game.survivor
	var st := s.stats
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	body.add_child(grid)
	var rows := [
		["win_st_days", str(game.clock.days_survived_int())],
		["win_st_date", _date_text()],
		["win_st_kills", str(int(st.get("kills", 0)))],
		["win_st_distance", UIUtil.fmt_num(float(st.get("distance", 0.0)) / 1000.0, 2) + " km"],
		["win_st_shots", str(int(st.get("shots", 0)))],
		["win_st_crafted", str(int(st.get("crafted", 0)))],
		["win_st_built", str(int(st.get("built", 0)))],
		["win_st_looted", str(int(st.get("items_looted", 0)))],
		["win_st_slept", UIUtil.fmt_num(float(st.get("hours_slept", 0.0)), 0) + " h"],
		["win_st_trades", str(int(s.stats.get("trades", 0)))],
		["win_st_missions", str(int(s.stats.get("missions", 0)))],
		["win_st_memories", "%d / %d" % [(s.profile.get("memories", []) as Array).size(), Data.memory_fragments.size()]],
		["win_st_mode", UIUtil.mode_name(game.mode_id)],
	]
	for r: Array in rows:
		grid.add_child(_label(Data.t(str(r[0])), &"DimLabel"))
		grid.add_child(_label(str(r[1])))


func _date_text() -> String:
	var d: Array = game.clock.date()
	return "%02d/%02d/%d" % [int(d[2]), int(d[1]), int(d[0])]
