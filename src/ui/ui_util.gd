class_name UIUtil
extends RefCounted
## Small stateless helpers shared by every front-end screen: guarded UI
## sounds, locale-aware number/date formatting, motion preference lookup,
## command-line test hooks and the retained-screenshot helper.

## Sound ids (assets/audio/audio.json "sfx").
const SFX_HOVER := "ui_hover"
const SFX_CLICK := "ui_click"
const SFX_CONFIRM := "ui_confirm"
const SFX_BACK := "ui_back"
const SFX_ERROR := "ui_error"
## Default wait before a --shot= screenshot is taken (seconds).
const SHOT_DELAY := 1.2


## Plays a UI sound through the Audio service if it is available.
static func sfx(id: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var audio := tree.root.get_node_or_null(^"Audio")
	if audio and audio.has_method(&"play_ui"):
		audio.call(&"play_ui", id)


## Connects hover and press sounds to [param b]. [param press_id] is played
## when the button is pressed (use [constant SFX_BACK] for back buttons).
static func wire_sounds(b: BaseButton, press_id: String = SFX_CLICK) -> void:
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			sfx(SFX_HOVER))
	if press_id != "":
		b.pressed.connect(func() -> void: sfx(press_id))


## True for a fresh (non-echo) "back" press: ui_cancel (Esc by default).
static func is_back_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_cancel", false, true)


## True when the player asked for reduced motion (Settings game.reduce_motion).
static func reduce_motion() -> bool:
	return bool(Settings.get_value("game", "reduce_motion", false))


## Removes and frees every child of [param node].
static func clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


# --- Formatting -------------------------------------------------------------------

## Formats [param v] with [param decimals] digits using the current locale's
## decimal separator (comma for pt_BR). Trailing ".0" is dropped when
## [param trim] is true.
static func fmt_num(v: float, decimals: int = 1, trim: bool = true) -> String:
	var s := String.num(v, decimals) if decimals > 0 else str(roundi(v))
	if decimals > 0 and s.find(".") < 0:
		s += "." + "0".repeat(decimals)
	if trim and s.contains("."):
		s = s.rstrip("0").trim_suffix(".")
	if Data.locale == "pt_BR":
		s = s.replace(".", ",")
	return s


## "1 day" / "N days" (localized, singular aware).
static func fmt_days(days: int) -> String:
	return Data.t("unit.day" if days == 1 else "unit.days", [days])


## "1 hour" / "N hours" (localized, singular aware).
static func fmt_hours(hours: int) -> String:
	return Data.t("unit.hour" if hours == 1 else "unit.hours", [hours])


## Local date + time for a unix timestamp (UTC seconds), in the locale's order.
static func fmt_date(unix: float) -> String:
	if unix <= 0.0:
		return "-"
	var bias_min: int = int(Time.get_time_zone_from_system().get("bias", 0))
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix) + bias_min * 60)
	var day: int = int(d.get("day", 1))
	var month: int = int(d.get("month", 1))
	var year: int = int(d.get("year", 1970))
	var hm := "%02d:%02d" % [int(d.get("hour", 0)), int(d.get("minute", 0))]
	if Data.locale == "pt_BR":
		return "%02d/%02d/%d %s" % [day, month, year, hm]
	return "%d-%02d-%02d %s" % [year, month, day, hm]


## Localized display name of a game mode id (falls back to the id).
static func mode_name(mode_id: String) -> String:
	var m: Dictionary = Data.modes.get(mode_id, {})
	if m.is_empty():
		return mode_id if mode_id != "" else "-"
	return Data.l(m.get("name", mode_id))


## Localized display name of a profession id (falls back to the id).
static func profession_name(prof_id: String) -> String:
	var p: Dictionary = Data.professions_by_id.get(prof_id, {})
	if p.is_empty():
		return prof_id if prof_id != "" else "-"
	return Data.l(p.get("name", prof_id))


## Localized skill name ("skill_<id>" string key, shared with gameplay code).
static func skill_name(skill_id: String) -> String:
	return Data.t("skill_" + skill_id)


# --- Command-line test hooks ---------------------------------------------------------

## Value of a "--name=value" user argument (after "--" on the command line),
## "" when absent; "1" for a bare "--name" flag.
static func cmd_arg(arg_name: String) -> String:
	var prefix := "--" + arg_name
	for a: String in OS.get_cmdline_user_args():
		if a == prefix:
			return "1"
		if a.begins_with(prefix + "="):
			return a.substr(prefix.length() + 1)
	return ""


## If "--shot=<png path>" was passed, saves a screenshot of [param node]'s
## viewport after [constant SHOT_DELAY] seconds (or "--shot-delay=") and quits.
## Used to capture retained UI evidence headlessly (xvfb).
static func maybe_screenshot(node: Node) -> void:
	var path := cmd_arg("shot")
	if path == "" or path == "1":
		return
	var delay := SHOT_DELAY
	var d := cmd_arg("shot-delay")
	if d != "":
		delay = maxf(float(d), 0.1)
	var tree := node.get_tree()
	tree.create_timer(delay, true, false, true).timeout.connect(func() -> void:
		var img := tree.root.get_viewport().get_texture().get_image()
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var err := img.save_png(path)
		print("UIUtil: screenshot ", path, " -> ", error_string(err))
		tree.quit())
