class_name StoryActorNode
extends ActorNode
## Visual for one person of the story mode ([StoryCast]): a named character
## or someone of a crowd. Walks, runs, stands, lies down; fades with the
## player's line of sight like the other people of the world.

var member: Dictionary
var _vis := 0.0
var _target_vis := 0.0
var _face := Vector2(0, 1)
var _last_pos := Vector2.ZERO
## Ground speed in tiles/s, smoothed, so the walk plays at the real pace.
var _ground := 0.0


## Shows member [param m] with look [param look] (an appearance dictionary).
func bind(m: Dictionary, look: Dictionary) -> void:
	member = m
	sprite.set_appearance(look)
	sprite.set_gore(float(look.get("gore", 0.0)))
	world_pos = StoryCast.pos_of(m)
	_last_pos = world_pos
	_face = Vector2(float(m.get("fx", 0.0)), float(m.get("fy", 1.0)))
	if _face.length() < 0.01:
		_face = Vector2(0, 1)
	sprite.play("idle", Iso.dir8_from_world(_face), 1.0, true)
	sprite.frame_f = randf() * float(sprite.anim_meta("idle").get("count", 1))
	modulate.a = 0.0
	sync()


## Whether the player can see this person now (fades smoothly).
func set_seen(seen: bool) -> void:
	_target_vis = 1.0 if seen else 0.0


func update_visual(delta: float) -> void:
	world_pos = StoryCast.pos_of(member)
	if delta > 0.0:
		var moved := world_pos.distance_to(_last_pos)
		var now := moved / delta if moved < 1.0 else 0.0
		_ground = lerpf(_ground, now, 1.0 - exp(-10.0 * delta))
	_last_pos = world_pos
	_vis = move_toward(_vis, _target_vis, delta * 3.0)
	modulate.a = _vis
	var want := Vector2(float(member.get("fx", 0.0)), float(member.get("fy", 1.0)))
	if want.length() > 0.01:
		var rate := deg_to_rad(float(Data.bal("story.turn_rate_deg", 420.0)))
		_face = Locomotion.turn_toward(_face, want.normalized(), rate * delta)
	var d := Iso.dir8_from_world(_face)
	var mode := str(member.get("mode", "idle"))
	var a := "idle"
	var spd := 1.0
	var loop := true
	if mode in ["down", "dead"]:
		a = "fall"
		loop = false
	elif mode == "cheer":
		a = "attack" if fmod(float(member.get("t", 0.0)), 2.4) < 0.5 else "idle"
	elif _ground > float(Data.bal("story.run_anim_from_speed", 2.6)):
		a = "run"
		spd = Locomotion.playback_rate(_ground, float(sprite.anim_meta("run").get("speed", 2.7)), 0.5, 1.6)
	elif _ground > 0.15:
		a = "walk"
		spd = Locomotion.playback_rate(_ground, float(sprite.anim_meta("walk").get("speed", 1.4)), 0.4, 2.5)
	sprite.play(a, d, spd, loop, loop)
	sprite.tick(delta)
	sync()
