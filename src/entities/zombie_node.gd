class_name ZombieNode
extends ActorNode
## Visual for a [Zombie] near the player. Fades in/out with player visibility.

var z: Zombie
var visibility := 0.0
var _target_vis := 0.0
var _groan_t := 0.0


func bind(zombie: Zombie) -> void:
	z = zombie
	z.node = self
	var rng := RandomNumberGenerator.new()
	rng.seed = z.seed
	var app := Appearance.random_zombie(rng, z.outfit)
	sprite.set_appearance(app)
	sprite.set_gore(clampf(0.25 + z.gore, 0.0, 1.0))
	world_pos = z.pos
	_groan_t = rng.randf_range(2.0, 12.0)
	modulate.a = 0.0
	sync()


## Sets whether the player can currently see this zombie (fades smoothly).
func set_seen(seen: bool) -> void:
	_target_vis = 1.0 if seen else 0.0


func update_visual(delta: float) -> void:
	world_pos = z.pos
	visibility = move_toward(visibility, _target_vis, delta * 3.0)
	modulate.a = visibility
	var d := Iso.dir8_from_world(z.facing)
	var a := "zwalk"
	var spd := 1.0
	var loop := true
	match z.state:
		"idle":
			a = "idle"
		"wander", "migrate", "investigate":
			spd = 0.7
		"chase":
			spd = clampf(z.chase_speed() / 0.62, 0.8, 3.2) * 0.8
		"attack", "bash":
			a = "zattack"
			loop = true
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
	sprite.play(a, d, spd, loop)
	sprite.tick(delta)
	sync()
	if z.state != "dead" and visibility > 0.1:
		_groan_t -= delta
		if _groan_t <= 0.0:
			_groan_t = randf_range(6.0, 16.0) if z.state != "chase" else randf_range(2.5, 6.0)
			Audio.play_at("zombie_groan", z.pos, -8.0, 0.15)
