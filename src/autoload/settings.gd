extends Node
## User settings (display, graphics, audio, language, controls), persisted to
## user://settings.cfg. Also owns the input map so every key can be remapped.

signal changed(section: String)

const PATH := "user://settings.cfg"

## Default key bindings. Each entry: action -> Array of event specs.
## Spec: {"k": physical keycode} or {"m": mouse button index}.
const DEFAULT_BINDINGS := {
	"move_up": [{"k": KEY_W}],
	"move_down": [{"k": KEY_S}],
	"move_left": [{"k": KEY_A}],
	"move_right": [{"k": KEY_D}],
	"run": [{"k": KEY_SHIFT}],
	"sneak": [{"k": KEY_CTRL}],
	"interact": [{"k": KEY_E}],
	"inventory": [{"k": KEY_I}, {"k": KEY_TAB}],
	"health": [{"k": KEY_H}],
	"map": [{"k": KEY_M}],
	"build": [{"k": KEY_C}],
	"crafting": [{"k": KEY_B}],
	"skills": [{"k": KEY_K}],
	"journal": [{"k": KEY_J}],
	"catalog": [{"k": KEY_L}],
	"reload": [{"k": KEY_R}],
	"push": [{"k": KEY_SPACE}],
	"dodge": [{"k": KEY_Q}],
	"flashlight": [{"k": KEY_F}],
	"pause": [{"k": KEY_ESCAPE}],
	"attack": [{"m": MOUSE_BUTTON_LEFT}],
	"aim": [{"m": MOUSE_BUTTON_RIGHT}],
	"zoom_in": [{"m": MOUSE_BUTTON_WHEEL_UP}, {"k": KEY_EQUAL}],
	"zoom_out": [{"m": MOUSE_BUTTON_WHEEL_DOWN}, {"k": KEY_MINUS}],
	"hotbar_1": [{"k": KEY_1}],
	"hotbar_2": [{"k": KEY_2}],
	"hotbar_3": [{"k": KEY_3}],
	"hotbar_4": [{"k": KEY_4}],
	"hotbar_5": [{"k": KEY_5}],
	"hotbar_6": [{"k": KEY_6}],
	"hotbar_7": [{"k": KEY_7}],
	"hotbar_8": [{"k": KEY_8}],
	"hotbar_9": [{"k": KEY_9}],
	"quick_save": [{"k": KEY_F5}],
	"screenshot": [{"k": KEY_F12}],
	# Gamepad-only actions (no default key).
	"look_up": [],
	"look_down": [],
	"look_left": [],
	"look_right": [],
	"hotbar_prev": [],
	"hotbar_next": [],
	"sneak_toggle": [],
	"zoom_cycle": [],
	"pad_menu": [],
}

## Gamepad layout, added to each action next to its keys. Xbox button names
## (PlayStation equivalents in [method pad_label]). Spec: {"j": button} or
## {"a": axis, "d": -1 or 1}. In menus the left stick moves a cursor instead
## (see the Pad autoload).
const PAD_BINDINGS := {
	"move_up": [{"a": JOY_AXIS_LEFT_Y, "d": -1}],
	"move_down": [{"a": JOY_AXIS_LEFT_Y, "d": 1}],
	"move_left": [{"a": JOY_AXIS_LEFT_X, "d": -1}],
	"move_right": [{"a": JOY_AXIS_LEFT_X, "d": 1}],
	"look_up": [{"a": JOY_AXIS_RIGHT_Y, "d": -1}],
	"look_down": [{"a": JOY_AXIS_RIGHT_Y, "d": 1}],
	"look_left": [{"a": JOY_AXIS_RIGHT_X, "d": -1}],
	"look_right": [{"a": JOY_AXIS_RIGHT_X, "d": 1}],
	"aim": [{"a": JOY_AXIS_TRIGGER_LEFT, "d": 1}],
	"attack": [{"a": JOY_AXIS_TRIGGER_RIGHT, "d": 1}],
	"run": [{"j": JOY_BUTTON_LEFT_SHOULDER}],
	"dodge": [{"j": JOY_BUTTON_RIGHT_SHOULDER}],
	"interact": [{"j": JOY_BUTTON_A}],
	"push": [{"j": JOY_BUTTON_B}],
	"reload": [{"j": JOY_BUTTON_X}],
	"inventory": [{"j": JOY_BUTTON_Y}],
	"flashlight": [{"j": JOY_BUTTON_DPAD_UP}],
	"map": [{"j": JOY_BUTTON_DPAD_DOWN}],
	"hotbar_prev": [{"j": JOY_BUTTON_DPAD_LEFT}],
	"hotbar_next": [{"j": JOY_BUTTON_DPAD_RIGHT}],
	"sneak_toggle": [{"j": JOY_BUTTON_LEFT_STICK}],
	"zoom_cycle": [{"j": JOY_BUTTON_RIGHT_STICK}],
	"pad_menu": [{"j": JOY_BUTTON_BACK}],
	"pause": [{"j": JOY_BUTTON_START}],
}

## String keys (assets/i18n) of the controller buttons and axes used in
## [constant PAD_BINDINGS]: "pad.j<button>" and "pad.a<axis>". Names are
## written out ("A / Xis") because the UI font has no ✕ ○ □ △ glyphs.
const PAD_NAME_PREFIX := "pad."

## Actions the player may rebind in the controls menu (display order).
const REBINDABLE := ["move_up", "move_down", "move_left", "move_right", "run", "sneak",
	"interact", "attack", "aim", "push", "dodge", "reload", "flashlight", "inventory",
	"health", "map", "build", "crafting", "skills", "journal", "catalog", "zoom_in", "zoom_out", "pause"]

var values: Dictionary = {
	"display": {"fullscreen": false, "vsync": true, "max_fps": 0, "ui_scale": 1.0},
	"graphics": {"quality": "high", "view_distance": 3, "rain_density": 1.0,
		"vegetation_sway": true, "blood": true, "vision_cone": true, "lights": true},
	"audio": {"master": 0.9, "music": 0.55, "sfx": 0.9, "ambient": 0.7, "ui": 0.8},
	"game": {"language": "", "tutorial": true, "autosave_hours": 6, "show_hints": true, "drive_mode": "screen", "move_keys": "screen", "settings_rev": SETTINGS_REV},
	"controls": {},
	"gamepad": {"cursor_speed": 1.0, "aim_assist": true},
	"access": {"colorblind": "off"},
	# In-game window places and sizes, written by GameWindows (name -> rect).
	"windows": {},
}


func _ready() -> void:
	load_settings()
	_apply_bindings()
	if str(values["game"]["language"]) == "":
		var sys := OS.get_locale()
		values["game"]["language"] = "pt_BR" if sys.begins_with("pt") else "en"
	apply_all()


## Reads settings from disk, keeping defaults for missing keys.
## Version of the saved settings layout (see [method migrate]).
const SETTINGS_REV := 2


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for section in values.keys():
		if not cfg.has_section(section):
			continue
		for key in cfg.get_section_keys(section):
			values[section][key] = cfg.get_value(section, key)
	migrate(values, int(cfg.get_value("game", "settings_rev", 0)))


## Upgrades settings saved by an older version (rev [param from_rev]).
## Rev 2: 0.9.0 saved "move keys along the streets" for everyone as its
## default; players asked for W/A/S/D straight across the screen, so that
## saved default goes back to "screen" (choosing "grid" again later sticks).
static func migrate(v: Dictionary, from_rev: int) -> void:
	if from_rev < 2 and str(v.get("game", {}).get("move_keys", "")) == "grid":
		v["game"]["move_keys"] = "screen"
	v["game"]["settings_rev"] = SETTINGS_REV


## Writes all settings to disk.
func save_settings() -> void:
	var cfg := ConfigFile.new()
	for section in values.keys():
		for key in values[section].keys():
			cfg.set_value(section, key, values[section][key])
	cfg.save(PATH)


func get_value(section: String, key: String, default: Variant = null) -> Variant:
	return values.get(section, {}).get(key, default)


## Sets a value, applies it immediately and persists.
## Graphics options set by each quality preset.
const QUALITY_PRESETS := {
	"low": {"view_distance": 2, "rain_density": 0.35, "vegetation_sway": false, "lights": false},
	"medium": {"view_distance": 3, "rain_density": 0.7, "vegetation_sway": true, "lights": true},
	"high": {"view_distance": 4, "rain_density": 1.0, "vegetation_sway": true, "lights": true},
}


## Selects quality preset [param q] and sets the graphics options it covers.
func apply_quality(q: String) -> void:
	var g: Dictionary = values["graphics"]
	g["quality"] = q
	var preset: Dictionary = QUALITY_PRESETS.get(q, {})
	for k: String in preset.keys():
		g[k] = preset[k]
	apply_all()
	save_settings()
	changed.emit("graphics")


func set_value(section: String, key: String, value: Variant) -> void:
	values[section][key] = value
	apply_all()
	save_settings()
	changed.emit(section)


## Applies display, audio and language settings to the running engine.
func apply_all() -> void:
	var disp: Dictionary = values["display"]
	if not Engine.is_editor_hint() and DisplayServer.get_name() != "headless":
		var want_fs := bool(disp["fullscreen"])
		var cur := DisplayServer.window_get_mode()
		var is_fs := cur == DisplayServer.WINDOW_MODE_FULLSCREEN or cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		if want_fs and not is_fs:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		elif not want_fs and is_fs:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if disp["vsync"] else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(disp["max_fps"])
	var tree := get_tree()
	if tree and tree.root:
		tree.root.content_scale_factor = clampf(float(disp["ui_scale"]), 0.75, 2.0)
	Data.locale = str(values["game"]["language"]) if str(values["game"]["language"]) != "" else "pt_BR"
	TranslationServer.set_locale(Data.locale)
	_apply_audio()


func _apply_audio() -> void:
	var a: Dictionary = values["audio"]
	for bus_name: String in ["Master", "Music", "SFX", "Ambient", "UI"]:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx < 0:
			continue
		var key: String = "master" if bus_name == "Master" else bus_name.to_lower()
		var v := clampf(float(a.get(key, 1.0)), 0.0, 1.0)
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(idx, v <= 0.001)


# --- Input map -------------------------------------------------------------

func _apply_bindings() -> void:
	for action in DEFAULT_BINDINGS.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		InputMap.action_erase_events(action)
		var specs: Array = values["controls"].get(action, DEFAULT_BINDINGS[action])
		for spec in specs + PAD_BINDINGS.get(action, []):
			var ev := _event_from_spec(spec)
			if ev:
				InputMap.action_add_event(action, ev)


func _event_from_spec(spec: Dictionary) -> InputEvent:
	if spec.has("k"):
		var e := InputEventKey.new()
		e.physical_keycode = int(spec["k"])
		return e
	if spec.has("m"):
		var m := InputEventMouseButton.new()
		m.button_index = int(spec["m"])
		return m
	if spec.has("j"):
		var j := InputEventJoypadButton.new()
		j.device = -1
		j.button_index = int(spec["j"])
		return j
	if spec.has("a"):
		var a := InputEventJoypadMotion.new()
		a.device = -1
		a.axis = int(spec["a"])
		a.axis_value = float(spec.get("d", 1))
		return a
	return null


## Controller button of [param action] ("A / Xis", "LT / L2"...), or ""
## when it has none.
static func pad_label(action: String) -> String:
	var specs: Array = PAD_BINDINGS.get(action, [])
	if specs.is_empty():
		return ""
	var spec: Dictionary = specs[0]
	var key := ("j%d" % int(spec["j"])) if spec.has("j") else ("a%d" % int(spec["a"]))
	return Data.t(PAD_NAME_PREFIX + key)


## Spec dictionary for an input event, or empty when unsupported.
static func spec_from_event(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var k: InputEventKey = ev
		var code := k.physical_keycode if k.physical_keycode != 0 else k.keycode
		return {"k": int(code)}
	if ev is InputEventMouseButton:
		return {"m": int((ev as InputEventMouseButton).button_index)}
	return {}


## Replaces the primary binding of [param action] with [param ev].
func rebind(action: String, ev: InputEvent) -> void:
	var spec := spec_from_event(ev)
	if spec.is_empty():
		return
	var specs: Array = (values["controls"].get(action, DEFAULT_BINDINGS[action]) as Array).duplicate()
	if specs.is_empty():
		specs.append(spec)
	else:
		specs[0] = spec
	values["controls"][action] = specs
	_apply_bindings()
	save_settings()
	changed.emit("controls")


func reset_bindings() -> void:
	values["controls"] = {}
	_apply_bindings()
	save_settings()
	changed.emit("controls")


## Human readable label of the primary binding of [param action].
func binding_label(action: String) -> String:
	var specs: Array = values["controls"].get(action, DEFAULT_BINDINGS.get(action, []))
	if specs.is_empty():
		return "-"
	return spec_label(specs[0])


## Label of one key or mouse binding spec ({"k": keycode} or {"m": button}).
func spec_label(spec: Dictionary) -> String:
	if spec.has("k"):
		return OS.get_keycode_string(int(spec["k"]))
	match int(spec.get("m", 0)):
		MOUSE_BUTTON_LEFT: return Data.t("key.mouse_left")
		MOUSE_BUTTON_RIGHT: return Data.t("key.mouse_right")
		MOUSE_BUTTON_MIDDLE: return Data.t("key.mouse_middle")
		MOUSE_BUTTON_WHEEL_UP: return Data.t("key.wheel_up")
		MOUSE_BUTTON_WHEEL_DOWN: return Data.t("key.wheel_down")
	return "Mouse %d" % int(spec.get("m", 0))


## Keys or mouse buttons bound to more than one action, counting every
## binding of every action (also the fixed ones: hotbar, quick save,
## screenshot): [[label, [action ids]], ...].
func binding_conflicts() -> Array:
	var by_sig: Dictionary = {}
	var labels: Dictionary = {}
	for action: String in DEFAULT_BINDINGS.keys():
		var specs: Array = values["controls"].get(action, DEFAULT_BINDINGS[action])
		for spec: Dictionary in specs:
			var sig := ("k%d" % int(spec["k"])) if spec.has("k") else ("m%d" % int(spec.get("m", 0)))
			var list: Array = by_sig.get(sig, [])
			if not action in list:
				list.append(action)
			by_sig[sig] = list
			labels[sig] = spec_label(spec)
	var out: Array = []
	for sig: String in by_sig.keys():
		if (by_sig[sig] as Array).size() > 1:
			out.append([labels[sig], by_sig[sig]])
	return out


## Chunk load radius derived from graphics settings.
func view_radius() -> int:
	return clampi(int(values["graphics"].get("view_distance", 3)), 2, 5)
