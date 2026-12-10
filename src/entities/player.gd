class_name Player
extends ActorNode
## The controlled survivor. Reads an input snapshot each frame (built by
## [GameSession]) and drives movement, combat and timed actions. All game
## rules live in [Survivor], [Combat] and the session; this node is the
## glue plus animation.

signal action_finished(label: String, ok: bool)

const RADIUS := 0.24

var game: GameSession
var s: Survivor

## Normalised world-space facing.
var facing := Vector2(1, 1).normalized()
var dir8 := 2
## normal, attack, shoot, push, dodge, reload, hit, action, sleep, dead, drive, climb
var state := "normal"
var state_t := 0.0
var state_dur := 0.0
var moving := false
var running := false
var sneaking := false
var aiming := false
var flashlight_on := false
var _hit_applied := false
var _step_t := 0.0
var _noise_t := 0.0
var _dodge_dir := Vector2.ZERO
var _climb_from := Vector2.ZERO
var _climb_to := Vector2.ZERO
var _fire_cd := 0.0
var _last_pos := Vector2.ZERO
## Current timed action: {label, dur, t, done: Callable, anim, keep_moving}.
var action: Dictionary = {}


func setup(g: GameSession, survivor: Survivor, pos: Vector2) -> void:
	game = g
	s = survivor
	world_pos = pos
	_last_pos = pos
	refresh_look()
	sync()


## Re-applies appearance (call after equipment changes).
func refresh_look() -> void:
	sprite.set_appearance(s.sprite_appearance())
	var wd := s.weapon_def()
	var visual := ""
	if wd.has("melee"):
		visual = str(wd["melee"].get("visual", ""))
	elif wd.has("firearm"):
		visual = str(wd["firearm"].get("visual", ""))
	sprite.set_weapon(visual)


func _bal(key: String, def: float) -> float:
	return float(Data.bal("player." + key, def))


## Main update. [param inp] keys: move (Vector2 screen-space), run, sneak, aim,
## attack, push, dodge, reload (bools), mouse_world (Vector2).
func update(delta: float, inp: Dictionary) -> void:
	if state == "dead":
		sprite.tick(delta)
		return
	var mods: Dictionary = s.survival.modifiers(s.body)
	_fire_cd = maxf(_fire_cd - delta, 0.0)
	state_t += delta
	var mouse_world: Vector2 = inp.get("mouse_world", world_pos + facing)
	aiming = bool(inp.get("aim", false)) and state in ["normal", "shoot"]
	match state:
		"normal":
			_update_normal(delta, inp, mods, mouse_world)
		"attack":
			_update_attack(delta, mods)
		"shoot":
			if state_t >= state_dur:
				state = "normal"
			_update_free_move(delta, inp, mods, 0.45)
		"push":
			if not _hit_applied and state_t >= state_dur * 0.4:
				_hit_applied = true
				Combat.player_push(game, self)
			if state_t >= state_dur:
				state = "normal"
		"dodge":
			var spd := _bal("dodge_speed", 5.5)
			world_pos = game.physics.move_circle(world_pos, _dodge_dir * spd * delta, RADIUS)
			if state_t >= state_dur:
				state = "normal"
		"reload":
			_update_free_move(delta, inp, mods, 0.5)
			if state_t >= state_dur:
				_finish_reload()
				state = "normal"
		"hit":
			if state_t >= state_dur:
				state = "normal"
		"action":
			_update_action(delta, inp, mods)
		"climb":
			var k := clampf(state_t / state_dur, 0.0, 1.0)
			world_pos = _climb_from.lerp(_climb_to, k)
			height = sin(k * PI) * 0.35
			if k >= 1.0:
				height = 0.0
				state = "normal"
		"sleep":
			pass
		"drive":
			pass
	if state != "drive":
		world_pos = game.physics.resolve(world_pos, RADIUS)
	var moved := world_pos.distance_to(_last_pos)
	if moved > 0.0 and moved < 2.0:
		s.stats["distance"] = float(s.stats.get("distance", 0.0)) + moved
	_last_pos = world_pos
	# No recovery while sprinting: the sprint cost is the whole story.
	if not (moving and running):
		s.survival.regen_endurance(delta, moving)
	_animate(delta)
	sync()


func _move_vector(inp: Dictionary) -> Vector2:
	var m: Vector2 = inp.get("move", Vector2.ZERO)
	if m == Vector2.ZERO:
		return Vector2.ZERO
	return Iso.screen_dir_to_world(m)


func _speed(mods: Dictionary) -> float:
	var base := _bal("walk_speed", 2.1)
	if running:
		base = _bal("run_speed", 3.9) * (1.0 + s.skills.level("sprinting") * 0.03)
	elif sneaking:
		base = _bal("sneak_speed", 1.15) * (1.0 + s.skills.level("stealth") * 0.02)
	if aiming:
		base = minf(base, _bal("aim_speed", 1.2))
	var enc := s.encumbrance()
	var enc_f := 1.0 if enc <= 1.0 else clampf(1.0 - (enc - 1.0) * 0.6, 0.35, 1.0)
	return base * float(mods["move"]) * s.fx("move_speed") * enc_f


func _update_free_move(delta: float, inp: Dictionary, mods: Dictionary, mult: float) -> void:
	var mv := _move_vector(inp)
	moving = mv != Vector2.ZERO
	running = false
	if moving:
		world_pos = game.physics.move_circle(world_pos, mv * _speed(mods) * mult * delta, RADIUS)
		_footsteps(delta, mv)


func _update_normal(delta: float, inp: Dictionary, mods: Dictionary, mouse_world: Vector2) -> void:
	var mv := _move_vector(inp)
	moving = mv != Vector2.ZERO
	sneaking = bool(inp.get("sneak", false))
	running = bool(inp.get("run", false)) and moving and not sneaking and bool(mods["can_run"]) and not aiming
	if running:
		s.survival.use_endurance(_bal("run_endurance_per_s", 3.2) * delta)
		s.skills.add_xp("sprinting", delta * 0.5)
		# Tripping while sprinting (the fall_chance trait scales it).
		if randf() < _bal("run_trip_per_s", 0.004) * s.fx("fall_chance") * delta:
			s.survival.use_endurance(_bal("trip_endurance", 15.0))
			game.message(Data.t("msg_tripped"), "warn")
	if sneaking and moving:
		s.skills.add_xp("stealth", delta * 0.15)
	if moving:
		world_pos = game.physics.move_circle(world_pos, mv * _speed(mods) * delta, RADIUS)
		_footsteps(delta, mv)
	# Facing: mouse while aiming/attacking, otherwise movement.
	var to_mouse := mouse_world - world_pos
	if aiming and to_mouse.length() > 0.05:
		facing = to_mouse.normalized()
	elif moving:
		facing = mv
	dir8 = Iso.dir8_from_world(facing)
	# Actions
	if bool(inp.get("attack", false)):
		if to_mouse.length() > 0.05:
			facing = to_mouse.normalized()
			dir8 = Iso.dir8_from_world(facing)
		if s.is_firearm_equipped():
			_try_shoot(mods)
		else:
			_start_melee(mods)
	elif bool(inp.get("push", false)):
		_start_state("push", 0.45 / float(mods["attack_speed"]))
		s.survival.use_endurance(_bal("push_endurance", 2.5))
	elif bool(inp.get("dodge", false)) and s.survival.endurance > 10.0:
		_dodge_dir = mv if moving else -facing
		_start_state("dodge", 0.3)
		s.survival.use_endurance(_bal("dodge_endurance", 9.0))
		Audio.play_at("dodge", world_pos, -6.0)
	elif bool(inp.get("reload", false)):
		start_reload()


func _start_state(st: String, dur: float) -> void:
	state = st
	state_t = 0.0
	state_dur = dur
	_hit_applied = false
	sprite.frame_f = 0.0
	sprite.finished = false


func _footsteps(delta: float, mv: Vector2) -> void:
	_step_t -= delta
	var interval := 0.32 if running else (0.62 if sneaking else 0.45)
	if _step_t <= 0.0:
		_step_t = interval
		var t := tile()
		var fname := game.world.floor_name_at(t.x, t.y)
		var surf := "hard"
		if GroundStyle.is_soft(fname) or fname.begins_with("sand"):
			surf = "grass"
		elif fname.begins_with("wood") or fname.begins_with("carpet") or fname.begins_with("floor_plank"):
			surf = "wood"
		Audio.play_at("footstep_" + surf, world_pos, -14.0 if sneaking else (-6.0 if running else -10.0), 0.12)
	_noise_t -= delta
	if _noise_t <= 0.0:
		_noise_t = 0.5
		var r := _bal("noise_walk", 3.0)
		if running:
			r = _bal("noise_run", 9.0)
		elif sneaking:
			r = _bal("noise_sneak", 1.5) * (1.0 - s.skills.level("stealth") * 0.06)
		r *= s.fx("stealth_noise")
		game.emit_noise(world_pos, r, "step")


# --- Melee -----------------------------------------------------------------

func _start_melee(mods: Dictionary) -> void:
	var wd := s.weapon_def()
	var m: Dictionary = wd.get("melee", {"speed": 1.4, "stamina": 2.5})
	var spd := float(m.get("speed", 1.0)) * float(mods["attack_speed"]) * s.fx("attack_speed")
	spd *= 1.0 + s.skills.level("melee") * 0.035
	spd *= 0.6 + 0.4 * clampf(s.survival.endurance / 40.0, 0.0, 1.0)
	_start_state("attack", 1.0 / maxf(spd, 0.3))
	s.survival.use_endurance(float(m.get("stamina", 3.0)))
	Audio.play_at("swing", world_pos, -8.0, 0.15)


func _update_attack(delta: float, mods: Dictionary) -> void:
	if not _hit_applied and state_t >= state_dur * 0.5:
		_hit_applied = true
		Combat.player_melee(game, self)
	if state_t >= state_dur:
		state = "normal"


# --- Firearms --------------------------------------------------------------

func _try_shoot(mods: Dictionary) -> void:
	if _fire_cd > 0.0:
		return
	var gun: Dictionary = s.equip["primary"]
	var f: Dictionary = s.weapon_def().get("firearm", {})
	if float(gun.get("c", 1.0)) <= 0.0:
		# Broken: the action jams.
		Audio.play_at("gun_empty", world_pos, -4.0)
		_fire_cd = 0.4
		game.message(Data.t("msg_gun_broken"), "info")
		return
	if int(gun.get("ammo", 0)) <= 0:
		Audio.play_at("gun_empty", world_pos, -4.0)
		_fire_cd = 0.4
		game.message(Data.t("msg_no_ammo"))
		return
	gun["ammo"] = int(gun.get("ammo", 0)) - 1
	_fire_cd = float(f.get("rate", 0.4))
	_start_state("shoot", minf(_fire_cd, 0.35))
	Combat.player_shoot(game, self, aiming)


## Begins reloading the equipped firearm if ammo is available.
func start_reload() -> void:
	var f: Dictionary = s.weapon_def().get("firearm", {})
	if f.is_empty() or state != "normal":
		return
	var gun: Dictionary = s.equip["primary"]
	if int(gun.get("ammo", 0)) >= int(f.get("mag", 1)):
		return
	if s.count_item(str(f.get("ammo", ""))) <= 0:
		game.message(Data.t("msg_no_ammo_reload"))
		return
	var t := float(f.get("reload", 2.0)) * (1.0 - s.skills.level("aiming") * 0.04)
	_start_state("reload", t / float(s.survival.modifiers(s.body)["action_speed"]))
	Audio.play_at("reload", world_pos, -6.0)


func _finish_reload() -> void:
	var f: Dictionary = s.weapon_def().get("firearm", {})
	var gun: Dictionary = s.equip["primary"]
	var need := int(f.get("mag", 1)) - int(gun.get("ammo", 0))
	var got := s.consume(str(f.get("ammo", "")), need)
	gun["ammo"] = int(gun.get("ammo", 0)) + got


# --- Timed actions ---------------------------------------------------------

## Starts a timed action (looting, eating, bandaging, building...).
## [param done] is called with no arguments on completion.
func start_action(label: String, duration: float, done: Callable, anim: String = "idle", keep_moving: bool = false) -> void:
	if state == "dead":
		return
	var mods: Dictionary = s.survival.modifiers(s.body)
	action = {"label": label, "dur": duration / float(mods["action_speed"]), "t": 0.0, "done": done,
		"anim": anim, "keep_moving": keep_moving}
	_start_state("action", float(action["dur"]))


func cancel_action() -> void:
	if state == "action":
		var label := str(action.get("label", ""))
		action = {}
		state = "normal"
		action_finished.emit(label, false)


func action_progress() -> float:
	if state != "action" or action.is_empty():
		return -1.0
	return clampf(state_t / maxf(float(action["dur"]), 0.01), 0.0, 1.0)


func _update_action(delta: float, inp: Dictionary, mods: Dictionary) -> void:
	var mv := _move_vector(inp)
	if mv != Vector2.ZERO and not bool(action.get("keep_moving", false)):
		cancel_action()
		return
	if bool(action.get("keep_moving", false)):
		_update_free_move(delta, inp, mods, 0.6)
	if state_t >= float(action["dur"]):
		var done: Callable = action["done"]
		var label := str(action["label"])
		action = {}
		state = "normal"
		if done.is_valid():
			done.call()
		action_finished.emit(label, true)


## Vaults through an open/broken window or over a low fence to [param to].
func climb(to: Vector2) -> void:
	_climb_from = world_pos
	_climb_to = to
	facing = (to - world_pos).normalized()
	dir8 = Iso.dir8_from_world(facing)
	_start_state("climb", _bal("climb_time", 0.9))
	game.emit_noise(world_pos, 5.0, "climb")


# --- Damage ----------------------------------------------------------------

## Plays the hit reaction (damage itself is applied by [Combat]).
func on_hit(from: Vector2) -> void:
	if state == "action":
		cancel_action()
	if state in ["normal", "attack", "reload", "shoot", "push", "action"]:
		_start_state("hit", 0.25)
	sprite.flash(Color(1.0, 0.3, 0.25), 0.7)


func die() -> void:
	state = "dead"
	sprite.play("fall", dir8, 1.0, false)


## Back on its feet after a respawn (see [method GameSession.respawn]).
func revive() -> void:
	action = {}
	state = "normal"
	state_t = 0.0
	visible = true
	refresh_look()
	sprite.play("idle", dir8)


# --- Animation -------------------------------------------------------------

func _animate(delta: float) -> void:
	var a := "idle"
	var spd := 1.0
	var loop := true
	match state:
		"normal", "shoot", "reload":
			if state == "reload":
				a = "reload"
			elif aiming or state == "shoot":
				a = "aim"
			elif moving:
				a = "sneak" if sneaking else "walk"
				spd = 1.55 if running else 1.0
			if moving and a in ["aim", "reload"]:
				a = "walk" if not aiming else "aim"
		"attack":
			a = "attack"
			spd = 4.0 / (state_dur * float(Data.chars_meta.get("stand", {}).get("anims", {}).get("attack", {}).get("fps", 10)))
			loop = false
		"push":
			a = "push"
			loop = false
		"dodge":
			a = "dodge"
			loop = false
		"hit":
			a = "hit"
			loop = false
		"action":
			a = str(action.get("anim", "idle"))
		"climb":
			a = "dodge"
			loop = false
		"sleep":
			a = "dead"
		"dead":
			a = "dead" if sprite.finished else "fall"
			loop = false
	if state == "sleep":
		sprite.play("dead", dir8)
	else:
		sprite.play(a, dir8, spd, loop)
	sprite.tick(delta)
