class_name Fishing
extends RefCounted
## Fishing at water tiles. Needs an item tagged "fishing_rod"; bait (tag
## "bait") raises the bite chance and is used up on a bite. Each cast is a timed
## action (game time runs faster while waiting) that trains the fishing skill,
## wears the rod and makes a little noise. All numbers come from balance.json
## "fishing.*".


static func _bal(key: String, def: float) -> float:
	return float(Data.bal("fishing." + key, def))


## Chance 0-1 that one cast catches something.
static func catch_chance(level: int, has_bait: bool, hour: float, raining: bool) -> float:
	var c := _bal("base_chance", 0.22) + float(level) * _bal("chance_per_level", 0.05)
	if has_bait:
		c += _bal("bait_bonus", 0.2)
	if (hour >= 5.0 and hour <= 8.0) or (hour >= 17.0 and hour <= 20.0):
		c += _bal("dawn_dusk_bonus", 0.1)
	if raining:
		c += _bal("rain_bonus", 0.05)
	return clampf(c, 0.02, 0.9)


## Interaction options for water tile [param tile].
static func options(game: GameSession, tile: Vector2i) -> Array:
	var rod := game.survivor.find_tag("fishing_rod")
	if rod.is_empty():
		return [{"label": Data.t("act_fish_need_rod"), "fn": func() -> void:
			game.message(Data.t("msg_need_rod"), "info"), "disabled": true}]
	return [{"label": Data.t("act_fish"), "fn": func() -> void: cast(game, tile)}]


## Starts one timed cast at [param tile].
static func cast(game: GameSession, tile: Vector2i) -> void:
	var s := game.survivor
	var rod := s.find_tag("fishing_rod")
	if rod.is_empty():
		game.message(Data.t("msg_need_rod"), "info")
		return
	var ts := _bal("time_scale", 10.0)
	var hours := _bal("cast_minutes", 30.0) / 60.0
	var real := maxf(hours / (game.clock.hours_per_second() * ts), 1.5)
	Audio.play_at("fishing_cast", game.player.world_pos, -6.0)
	game.player.start_action(Data.t("act_fishing"), real, func() -> void:
		var bait := s.find_tag("bait")
		var chance := catch_chance(s.skills.level("fishing"), not bait.is_empty(), game.clock.hour_of_day(),
			game.weather.rain > 0.1)
		var dur := maxf(float(Data.item(str(rod["id"])).get("tool", {}).get("durability", 100)), 1.0)
		rod["c"] = maxf(float(rod.get("c", 1.0)) - 1.0 / dur, 0.0)
		game.emit_noise(Vector2(tile) + Vector2(0.5, 0.5), _bal("noise", 3.0), "splash")
		if game.rng.randf() < chance:
			if not bait.is_empty():
				game.survivor.consume(str(bait["id"]), 1)
			var big := game.rng.randf() < _bal("big_fish_base", 0.35) + s.skills.level("fishing") * 0.04
			var id := "raw_fish" if big else "small_fish"
			var it := Items.make(id, 1, game.clock.hours)
			if not s.give(it):
				var pt := game.player.tile()
				game.world.drop_item(pt.x, pt.y, it)
				game.renderer.refresh_tile(pt)
			s.skills.add_xp("fishing", _bal("xp_catch", 8.0))
			Audio.play_at("fishing_splash", game.player.world_pos, -4.0)
			game.message(Data.t("msg_fish_caught", [Data.item_name(id)]), "good")
		else:
			s.skills.add_xp("fishing", _bal("xp_miss", 2.0))
			game.message(Data.t("msg_fish_none"), "dim")
		if float(rod.get("c", 1.0)) <= 0.0:
			game.message(Data.t("msg_rod_broke"), "warn"), "idle", false)
	game.player.action["ts"] = ts
