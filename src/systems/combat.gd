class_name Combat
extends RefCounted
## Combat rules: melee swings, shoves/stomps, firearm shots and zombie
## attacks on the player. Stateless — every function receives the session.
## Tuning values come from balance.json ("combat.*") and item definitions.

const UNARMED := {"damage": 0.3, "range": 0.95, "arc": 70, "speed": 1.6, "stamina": 2.0, "noise": 3,
	"durability": 0, "crit": 0.03, "knockback": 0.25, "max_hits": 1, "blade": false}


static func _b(key: String, def: float) -> float:
	return float(Data.bal("combat." + key, def))


## Zombies in a cone in front of [param origin] sorted by distance.
static func targets_in_arc(game: GameSession, origin: Vector2, facing: Vector2, reach: float, arc_deg: float) -> Array[Zombie]:
	var out: Array[Zombie] = []
	var half := deg_to_rad(arc_deg) * 0.5
	for z in game.zombies.query(origin, reach + 0.3):
		var to := z.pos - origin
		var d := to.length()
		if d > reach + 0.25:
			continue
		if d > 0.2 and absf(facing.angle_to(to)) > half:
			continue
		if not game.physics.line_of_sight(origin, z.pos):
			continue
		out.append(z)
	out.sort_custom(func(a: Zombie, b: Zombie) -> bool: return a.pos.distance_squared_to(origin) < b.pos.distance_squared_to(origin))
	return out


## Resolves a melee swing of the player at the swing's impact frame.
static func player_melee(game: GameSession, p: Player) -> void:
	var s := p.s
	var wd := s.weapon_def()
	var m: Dictionary = wd.get("melee", UNARMED)
	var mods: Dictionary = s.survival.modifiers(s.body)
	var reach := float(m.get("range", 1.0))
	var hits := targets_in_arc(game, p.world_pos, p.facing, reach, float(m.get("arc", 80)))
	var max_hits := int(m.get("max_hits", 1))
	var weapon_id := str(s.equip["primary"].get("id", "")) if not (s.equip["primary"] as Dictionary).is_empty() else ""
	game.emit_noise(p.world_pos, float(m.get("noise", 5)), "melee")
	if hits.is_empty():
		return
	var skill := s.skills.level("melee")
	var strength := s.skills.level("strength")
	var item: Dictionary = s.equip["primary"]
	var cond := float(item.get("c", 1.0)) if not item.is_empty() else 1.0
	var n := 0
	for z in hits:
		if n >= max_hits:
			break
		n += 1
		var dmg := float(m.get("damage", 0.5)) * float(mods["melee_damage"]) * s.fx("melee_damage")
		dmg *= (1.0 + skill * _b("melee_skill_bonus", 0.06)) * (1.0 + strength * _b("strength_bonus", 0.03))
		dmg *= 0.6 + 0.4 * cond
		if n > 1:
			dmg *= _b("multi_hit_falloff", 0.6)
		var crit := float(m.get("crit", 0.05)) + skill * 0.01
		var knock := float(m.get("knockback", 0.3)) * (1.0 + strength * 0.05)
		if z.state == "down" or z.crawler:
			dmg *= _b("downed_bonus", 1.6)
		if game.rng.randf() < crit:
			dmg *= _b("crit_mult", 2.2)
			knock = 1.0
		var blade := bool(m.get("blade", false))
		Audio.play_at("hit_blade" if blade else "hit_blunt", z.pos, -3.0, 0.12)
		game.zombies.damage(z, dmg, p.world_pos, knock, weapon_id)
		s.skills.add_xp("melee", _b("xp_melee_hit", 2.0))
		s.skills.add_xp("strength", _b("xp_strength_hit", 0.6))
	if not item.is_empty() and int(m.get("durability", 0)) > 0:
		var loss := 1.0 / float(m["durability"]) * (1.0 - skill * 0.04)
		item["c"] = cond - loss
		if float(item["c"]) <= 0.0:
			s.equip["primary"] = {}
			Audio.play_at("weapon_break", p.world_pos)
			game.message(Data.t("msg_weapon_broke", [Data.item_name(weapon_id)]), "warn")
			p.refresh_look()


## Shove (Space): pushes standing zombies back or stomps a downed one.
static func player_push(game: GameSession, p: Player) -> void:
	var s := p.s
	var strength := s.skills.level("strength")
	var hits := targets_in_arc(game, p.world_pos, p.facing, _b("push_range", 1.05), _b("push_arc", 110.0))
	game.emit_noise(p.world_pos, 2.5, "push")
	if hits.is_empty():
		return
	var z: Zombie = hits[0]
	if z.state == "down" or z.crawler:
		var dmg := _b("stomp_damage", 0.55) * (1.0 + strength * 0.06) * s.fx("melee_damage")
		Audio.play_at("stomp", z.pos, -2.0)
		game.zombies.damage(z, dmg, p.world_pos, 0.0, "stomp")
		s.skills.add_xp("strength", 1.0)
		return
	for zz in hits:
		var chance := _b("push_knockdown", 0.3) + strength * 0.04
		if game.rng.randf() < chance:
			game.zombies.knock_down(zz, p.world_pos)
		else:
			var away := (zz.pos - p.world_pos).normalized()
			zz.pos = game.physics.move_circle(zz.pos, away * _b("push_distance", 0.55), 0.22)
			zz.attack_t = -0.6
	Audio.play_at("push", p.world_pos, -6.0)
	s.skills.add_xp("strength", 0.4)


## Fires the equipped firearm towards the player's facing.
static func player_shoot(game: GameSession, p: Player, aimed: bool) -> void:
	var s := p.s
	var wd := s.weapon_def()
	var f: Dictionary = wd.get("firearm", {})
	var item: Dictionary = s.equip["primary"]
	var weapon_id := str(item.get("id", ""))
	var mods: Dictionary = s.survival.modifiers(s.body)
	var aim_lvl := s.skills.level("aiming")
	var spread := float(f.get("spread", 5.0)) * float(mods["spread"]) / s.fx("aim_accuracy")
	spread *= (1.0 - aim_lvl * _b("aim_skill_spread", 0.06))
	if not aimed:
		spread *= _b("hipfire_spread", 2.2)
	if p.moving:
		spread *= _b("moving_spread", 1.4)
	var rng_v := float(f.get("range", 15.0))
	var pellets := int(f.get("pellets", 1))
	var noise := float(f.get("noise", 40.0))
	game.emit_noise(p.world_pos, noise, "gunshot")
	Audio.play_at("gun_" + str(f.get("sound", f.get("visual", "pistol"))), p.world_pos, 0.0, 0.05)
	if noise >= 20.0:
		game.muzzle_flash(p.world_pos + p.facing * 0.5)
	s.stats["shots"] = int(s.stats.get("shots", 0)) + 1
	s.skills.add_xp("aiming", _b("xp_aim_shot", 0.5))
	s.survival.panic = maxf(s.survival.panic - 2.0, 0.0)
	var hit_any := false
	for i in pellets:
		var ang := p.facing.angle() + deg_to_rad(game.rng.randf_range(-spread, spread) * 0.5)
		var dirv := Vector2.from_angle(ang)
		var wall_d := game.physics.ray_distance(p.world_pos, dirv, rng_v)
		var best: Zombie = null
		var best_t := wall_d
		for z in game.zombies.query(p.world_pos, rng_v):
			var rel := z.pos - p.world_pos
			var t := rel.dot(dirv)
			if t < 0.1 or t > best_t:
				continue
			var perp := absf(rel.cross(dirv))
			var radius := 0.32 if not (z.state == "down" or z.crawler) else 0.22
			if perp < radius:
				best = z
				best_t = t
		# v0.9 Brazilian items: a gas cylinder in the line of fire takes the shot.
		var shot_t := BrItems.on_shot(game, weapon_id, p.world_pos, dirv, best_t)
		if shot_t < best_t:
			best = null
			best_t = shot_t
		var end := p.world_pos + dirv * best_t
		game.tracer(p.world_pos + dirv * 0.4, end)
		if best == null:
			continue
		# Falloff past the effective range.
		var falloff := clampf(1.3 - best_t / rng_v, 0.35, 1.0)
		var dmg := float(f.get("damage", 2.0)) * falloff * (1.0 + aim_lvl * 0.05)
		if pellets > 1:
			dmg = float(f.get("damage", 2.0)) / float(pellets) * 1.6 * falloff
		var crit := _b("headshot_chance", 0.08) + aim_lvl * 0.025
		if aimed and game.rng.randf() < crit:
			dmg *= _b("headshot_mult", 3.0)
		game.zombies.damage(best, dmg, p.world_pos, float(f.get("knockback", 0.4)), weapon_id)
		hit_any = true
	if hit_any:
		s.skills.add_xp("aiming", _b("xp_aim_hit", 3.0))
	var dur := int(f.get("durability", 0))
	if dur > 0:
		item["c"] = float(item.get("c", 1.0)) - 1.0 / float(dur)
		if float(item["c"]) <= 0.0:
			item["c"] = 0.0
			s.equip["primary"] = {}
			s.main.add(item)
			game.message(Data.t("msg_gun_broke", [Data.item_name(weapon_id)]), "warn")
			p.refresh_look()


## A zombie's attack lands (or misses) on the player.
static func zombie_hit_player(game: GameSession, z: Zombie) -> void:
	var p := game.player
	var s := p.s
	var to_z := (z.pos - p.world_pos).normalized()
	var from_behind := p.facing.dot(to_z) < -0.2
	# Defence roll.
	var defend := _b("base_defense", 0.22) + s.skills.level("melee") * 0.015
	if not from_behind:
		defend += 0.12
	if p.state == "attack":
		defend -= 0.1
	if p.sneaking:
		defend -= 0.05
	var attackers := 0
	for o in game.zombies.query(p.world_pos, 1.3):
		if o.state == "attack":
			attackers += 1
	defend -= maxf(attackers - 1, 0) * 0.08
	if game.rng.randf() < clampf(defend, 0.03, 0.6):
		Audio.play_at("swing", z.pos, -8.0)
		return
	# Dragged down: surrounded from behind.
	if attackers >= 3 and from_behind and game.rng.randf() < _b("drag_down_chance", 0.12) * (attackers - 2):
		for i in 3:
			s.body.inflict(["neck", "torso", "arm_l"][i], "bite", 1.0, 30.0, float(game.options.get("bite_infection", 0.9)))
		s.body.last_damage_cause = "zombie_attack"
		game.message(Data.t("msg_dragged_down"), "danger")
		p.on_hit(z.pos)
		return
	var part := s.body.random_hit_part(from_behind)
	if z.crawler or z.state == "down":
		part = ["leg_l", "leg_r", "foot_l", "foot_r"][game.rng.randi() % 4]
	var r := game.rng.randf()
	var bite_p := _b("bite_chance", 0.16) * s.fx("bite_chance") + (0.14 if from_behind else 0.0)
	var kind := "scratch"
	if r < bite_p:
		kind = "bite"
	elif r < bite_p + _b("laceration_chance", 0.3):
		kind = "laceration"
	var strength := float(game.options.get("zombie_strength", 1.0))
	var prot := s.protection(part, kind)
	p.on_hit(z.pos)
	s.survival.panic = minf(s.survival.panic + 12.0 * s.fx("panic_rate"), 100.0)
	s.survival.stress = minf(s.survival.stress + 3.0, 100.0)
	if game.rng.randf() < prot:
		_wear_clothing(s, part)
		game.message(Data.t("msg_clothes_saved", [Data.t("part_" + part)]), "info")
		Audio.play_at("cloth_tear", p.world_pos, -6.0)
		return
	var dmg := {"scratch": 4.0, "laceration": 7.5, "bite": 12.0}[kind] as float
	dmg *= strength
	var sev := game.rng.randf_range(0.3, 0.9) * strength
	var chance := float(game.options.get(kind + "_infection", 0.0))
	if kind == "laceration":
		chance = float(game.options.get("laceration_infection", 0.25))
	elif kind == "scratch":
		chance = float(game.options.get("scratch_infection", 0.08))
	else:
		chance = float(game.options.get("bite_infection", 0.9))
	# A very hard tearing blow opens a deep wound (stitches stop it).
	var wound_kind := kind
	if kind == "laceration" and sev > _b("deep_wound_severity", 0.75):
		wound_kind = "deep"
	var w := s.body.inflict(part, wound_kind, sev, dmg, chance)
	s.body.last_damage_cause = "zombie_attack"
	_wear_clothing(s, part)
	game.splatter(p.world_pos, 1)
	Audio.play_at("player_hurt", p.world_pos, -2.0)
	game.message(Data.t("msg_wound_" + kind, [Data.t("part_" + part)]), "danger")
	Events.player_hurt.emit(part, w)


static func _wear_clothing(s: Survivor, part: String) -> void:
	for slot in BodyHealth.SLOT_COVERS.keys():
		if not part in BodyHealth.SLOT_COVERS[slot]:
			continue
		var it: Dictionary = s.equip.get(slot, {})
		if not it.is_empty():
			it["c"] = maxf(float(it.get("c", 1.0)) - 0.06, 0.0)
			# Bloody clothes
			it["bl"] = minf(float(it.get("bl", 0.0)) + 0.2, 1.0)
