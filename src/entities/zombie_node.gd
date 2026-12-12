class_name ZombieNode
extends ActorNode
## Visual for a [Zombie] near the player. Fades in/out with player visibility.

var z: Zombie
var visibility := 0.0
var _target_vis := 0.0
var _groan_t := 0.0
## Where the body faces on screen: turns toward [member Zombie.facing]
## instead of snapping to it.
var _face := Vector2(0, 1)
var _last_pos := Vector2.ZERO
## Ground speed in tiles/s, measured from how far the zombie moved and
## smoothed; the shamble plays at this pace so its feet do not skate.
var _ground := 0.0


func bind(zombie: Zombie) -> void:
	z = zombie
	z.node = self
	var rng := RandomNumberGenerator.new()
	rng.seed = z.seed
	var app := Appearance.random_zombie(rng, z.outfit)
	sprite.set_appearance(app)
	sprite.set_gore(clampf(0.25 + z.gore, 0.0, 1.0))
	world_pos = z.pos
	_last_pos = z.pos
	_ground = 0.0
	_face = z.facing if z.facing != Vector2.ZERO else Vector2(0, 1)
	# Each zombie starts at its own point of the shamble: a crowd stepping
	# in time looks like a parade.
	sprite.play("zwalk", Iso.dir8_from_world(_face), 1.0, true)
	sprite.frame_f = rng.randf() * float(sprite.anim_meta("zwalk").get("count", 8))
	_groan_t = rng.randf_range(2.0, 12.0)
	modulate.a = 0.0
	sync()


## Sets whether the player can currently see this zombie (fades smoothly).
func set_seen(seen: bool) -> void:
	_target_vis = 1.0 if seen else 0.0


func update_visual(delta: float) -> void:
	world_pos = z.pos
	if delta > 0.0:
		var moved := z.pos.distance_to(_last_pos)
		# A jump (pushed out of a car, a climb ending) is not walking.
		var now := moved / delta if moved < 1.0 else 0.0
		_ground = lerpf(_ground, now, 1.0 - exp(-8.0 * delta))
	_last_pos = z.pos
	visibility = move_toward(visibility, _target_vis, delta * 3.0)
	modulate.a = visibility
	if z.state != "down" and z.state != "dead":
		var rate := deg_to_rad(float(Data.bal("zombie.visual_turn_rate_deg", 360.0)))
		_face = Locomotion.turn_toward(_face, z.facing, rate * delta)
	var d := Iso.dir8_from_world(_face)
	var a := "zwalk"
	var spd := 1.0
	var loop := true
	match z.state:
		"idle":
			a = "idle"
			spd = 0.6
		"wander", "migrate", "investigate", "chase":
			if _ground < 0.1:
				# Stopped (blocked, or between wander legs): stand and sway.
				a = "idle"
				spd = 0.6
			elif _ground > float(Data.bal("zombie.run_anim_from_speed", 2.0)):
				# Sprinters run like the living did.
				a = "run"
				spd = Locomotion.playback_rate(_ground, float(sprite.anim_meta("run").get("speed", 2.7)), 0.5, 1.6)
			else:
				spd = Locomotion.playback_rate(_ground, float(sprite.anim_meta("zwalk").get("speed", 0.66)), 0.4, 3.0)
		"attack", "bash":
			a = "zattack"
			loop = true
		"maul":
			if _ground > 0.1:
				spd = Locomotion.playback_rate(_ground, float(sprite.anim_meta("zwalk").get("speed", 0.66)), 0.4, 3.0)
			else:
				a = "zattack"
		"climb":
			a = "zwalk"
			spd = 0.5
		"down":
			a = "fall"
			loop = false
		"dead":
			a = "fall"
			loop = false
	if z.crawler and z.state != "dead":
		a = "crawl"
		spd = 1.0
	sprite.play(a, d, spd, loop, loop)
	sprite.tick(delta)
	sync()
	if z.state != "dead" and visibility > 0.1:
		_groan_t -= delta
		if _groan_t <= 0.0:
			_groan_t = randf_range(6.0, 16.0) if z.state != "chase" else randf_range(2.5, 6.0)
			Audio.play_at("zombie_groan", z.pos, -8.0, 0.15)
