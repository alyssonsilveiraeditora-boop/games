extends Node
## Gamepad support shared by every screen.
##
## - Knows whether the player is on a controller ([member using_pad]): any
##   button or stick push switches to it, the keyboard or a real mouse move
##   switches back.
## - Gives the right stick as a screen direction for aiming ([method aim_vector]).
## - Drives a virtual mouse cursor whenever a menu or window is open: the left
##   stick moves it, A clicks, X right-clicks, B goes back (Esc) and the right
##   stick scrolls. Every screen and window works this way without needing
##   its own controller navigation. The current scene says whether it is in
##   a menu through an optional [code]pad_ui_mode()[/code] method; scenes
##   without one (main menu, character creation...) are always menus.
##
## Events this node makes up carry the meta "pad" so they do not count as
## the mouse being used again.

## Emitted when the player switches between controller and keyboard/mouse.
signal device_changed(using_pad: bool)

const STICK_DEADZONE := 0.22
## Cursor speed at full stick, in screen pixels per second (times the
## "gamepad/cursor_speed" setting).
const CURSOR_SPEED := 900.0
const SCROLL_EVERY_S := 0.12

## True while the last input came from a controller.
var using_pad := false
## True while the left stick drives the mouse cursor (controller in a menu).
var cursor_active := false

var _a_down := false
var _scroll_t := 0.0
var _last_warp := Vector2(-9999, -9999)


func _ready() -> void:
	# Keeps reading the controller while the game is paused, so the pause
	# menu can be used with the stick, A and B.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _set_using(on: bool) -> void:
	if on == using_pad:
		return
	using_pad = on
	_update_cursor_mode()
	device_changed.emit(on)


## Right-stick direction in screen space (zero inside the dead zone).
func aim_vector() -> Vector2:
	return Input.get_vector("look_left", "look_right", "look_up", "look_down", STICK_DEADZONE)


## Left-stick vector (the movement actions), used to move the cursor.
func left_stick() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_up", "move_down", STICK_DEADZONE)


func _ui_mode() -> bool:
	var sc := get_tree().current_scene
	if sc != null and sc.has_method("pad_ui_mode"):
		return bool(sc.call("pad_ui_mode"))
	return true


func _input(event: InputEvent) -> void:
	if event.has_meta("pad"):
		return
	if event is InputEventJoypadButton:
		_set_using(true)
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) > 0.5:
			_set_using(true)
	elif event is InputEventKey or event is InputEventMouseButton:
		_set_using(false)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.relative.length() > 4.0 and mm.position.distance_to(_last_warp) > 3.0:
			_set_using(false)
	if not cursor_active:
		return
	if event is InputEventJoypadButton:
		var b := event as InputEventJoypadButton
		match b.button_index:
			JOY_BUTTON_START:
				return
			JOY_BUTTON_A:
				_a_down = b.pressed
				_click(MOUSE_BUTTON_LEFT, b.pressed)
			JOY_BUTTON_X:
				_click(MOUSE_BUTTON_RIGHT, b.pressed)
			JOY_BUTTON_B:
				if b.pressed:
					_key(KEY_ESCAPE)
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	var want := using_pad and _ui_mode()
	if want != cursor_active:
		cursor_active = want
		if not want and _a_down:
			_a_down = false
			_click(MOUSE_BUTTON_LEFT, false)
		_update_cursor_mode()
	if not cursor_active:
		return
	var vp := get_viewport()
	var v := left_stick()
	if v != Vector2.ZERO:
		var speed := CURSOR_SPEED * float(Settings.get_value("gamepad", "cursor_speed", 1.0))
		var from := vp.get_mouse_position()
		var to := move_cursor(from, v, speed * delta, vp.get_visible_rect().size)
		_last_warp = to
		vp.warp_mouse(to)
		var mm := InputEventMouseMotion.new()
		mm.position = to
		mm.global_position = to
		mm.relative = to - from
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT if _a_down else 0
		mm.set_meta("pad", true)
		Input.parse_input_event(mm)
	_scroll_t -= delta
	var r := aim_vector()
	if absf(r.y) > 0.5 and _scroll_t <= 0.0:
		_scroll_t = SCROLL_EVERY_S
		var wheel := MOUSE_BUTTON_WHEEL_DOWN if r.y > 0.0 else MOUSE_BUTTON_WHEEL_UP
		_click(wheel, true)
		_click(wheel, false)


## New cursor position: [param from] moved along stick [param v] by up to
## [param step] pixels, kept inside a screen of [param screen] size.
static func move_cursor(from: Vector2, v: Vector2, step: float, screen: Vector2) -> Vector2:
	var p := from + v * step
	return Vector2(clampf(p.x, 0.0, maxf(screen.x - 1.0, 0.0)), clampf(p.y, 0.0, maxf(screen.y - 1.0, 0.0)))


func _click(button: MouseButton, pressed: bool) -> void:
	var p := get_viewport().get_mouse_position()
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = pressed
	ev.position = p
	ev.global_position = p
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if (button == MOUSE_BUTTON_LEFT and pressed) else 0
	ev.set_meta("pad", true)
	Input.parse_input_event(ev)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		ev.set_meta("pad", true)
		Input.parse_input_event(ev)


## Moves the mouse cursor to [param pos] (viewport pixels), e.g. onto a
## menu that is about to open, without it counting as a real mouse move.
func warp_to(pos: Vector2) -> void:
	_last_warp = pos
	get_viewport().warp_mouse(pos)


## Shows the mouse cursor except while playing on a controller (aiming is
## done with the right stick, so the arrow would only get in the way).
func _update_cursor_mode() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var hide := using_pad and not cursor_active
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if hide else Input.MOUSE_MODE_VISIBLE
