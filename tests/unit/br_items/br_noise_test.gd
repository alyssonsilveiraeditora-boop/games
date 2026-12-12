extends "res://tests/framework/test_case.gd"
## v0.9 noise gadgets (BrItems): the rojão bursts loud enough to pull the dead
## from far away and lands where it was thrown (never through a wall), the
## apito is a short-range lure, the pandeiro lifts the mood, missing sound
## files fall back to existing sounds, and the "effects" of Brazilian food and
## drink change the needs.


func test_the_rocket_is_a_far_reaching_lure_and_the_whistle_a_closer_one() -> void:
	var rocket := BrItems.rocket_noise()
	var whistle := BrItems.whistle_noise()
	var alarm := float(Data.bal("item_uses.noise_maker_radius", 24.0))
	assert_true(rocket >= 45.0, "the rocket carries at least as far as a pistol shot (45)")
	assert_gt(rocket, whistle, "the rocket is louder than the whistle")
	assert_gt(whistle, alarm, "the whistle is louder than the noise maker")
	assert_lt(rocket, float(Data.bal("br_items.botijao.noise", 0.0)), "the gas cylinder blast is the loudest")
	assert_lt(float(Data.bal("br_items.pandeiro.noise", 99.0)), whistle, "the pandeiro is quieter than the whistle")


func test_the_rocket_flies_towards_the_aim_up_to_its_range_and_stops_short_of_a_wall() -> void:
	var from := Vector2(10, 10)
	var near := BrItems.landing(from, Vector2(13, 14), 12.0, 50.0)
	assert_near(near.x, 13.0, 0.001, "within range: where aimed (x)")
	assert_near(near.y, 14.0, 0.001, "within range: where aimed (y)")
	var far := BrItems.landing(from, Vector2(40, 10), 12.0, 50.0)
	assert_near(far.x, 22.0, 0.001, "beyond range: at the range")
	assert_near(far.y, 10.0, 0.001, "along the aim")
	var wall := BrItems.landing(from, Vector2(40, 10), 12.0, 5.0)
	assert_near(wall.x, 14.7, 0.001, "a wall 5 tiles away: just in front of it")
	assert_eq(BrItems.landing(from, from, 12.0, 50.0), from, "aimed at the feet")
	assert_gt(float(Data.bal("br_items.rojao.fuse_s", 0.0)), 0.5, "a short fuse before the burst")


func test_the_rojao_and_the_whistle_do_no_harm() -> void:
	for id: String in [BrItems.ROCKET, BrItems.WHISTLE, BrItems.DRUM]:
		var def := Data.item(id)
		assert_false(def.has("melee") or def.has("firearm"), id + " is not a weapon")
	assert_false(Data.bal("br_items.rojao", {}).has("damage"), "the rojão has no damage value")


func test_every_new_sound_plays_an_existing_sound_while_its_file_is_missing() -> void:
	for id: String in BrItems.SOUND_FALLBACK.keys():
		var s := BrItems.sound(id)
		assert_true(BrItems.has_sound(s), "%s plays %s, which exists" % [id, s])


func test_effects_change_the_needs_within_0_and_100() -> void:
	var sv := Survival.new()
	sv.stress = 50.0
	sv.panic = 3.0
	sv.sleepiness = 95.0
	BrItems.apply_effects(sv, {"stress": -12.0, "panic": -10.0, "sleepiness": 20.0, "bogus": 5.0}, 0.5)
	assert_near(sv.stress, 44.0, 0.001, "half a portion: half the effect")
	assert_near(sv.panic, 0.0, 0.001, "never below 0")
	assert_near(sv.sleepiness, 100.0, 0.001, "never above 100")


func test_brazilian_drinks_calm_wake_or_cheer() -> void:
	var maracuja: Dictionary = Data.item("suco_maracuja").get("effects", {})
	assert_lt(float(maracuja.get("stress", 0.0)), 0.0, "passion fruit juice lowers stress")
	assert_lt(float(maracuja.get("panic", 0.0)), 0.0, "and panic")
	var cafe: Dictionary = Data.item("cafe_coado").get("effects", {})
	assert_lt(float(cafe.get("sleepiness", 0.0)), -10.0, "filter coffee keeps you awake")
	var drum: Dictionary = Data.bal("br_items.pandeiro.effects", {})
	assert_lt(float(drum.get("boredom", 0.0)), 0.0, "the pandeiro beats boredom")
	assert_lt(float(drum.get("unhappiness", 0.0)), 0.0, "and sadness")
	for id: String in ["cerveja_garrafa", "caipirinha", "feijoada", "acai", "caldo_de_cana", "cafe_coado", "suco_maracuja"]:
		var fx: Dictionary = Data.item(id).get("effects", {})
		for k: String in fx.keys():
			assert_true(k in BrItems.EFFECT_STATS, "%s: effect %s is a need" % [id, k])


func test_the_600_ml_beer_leaves_an_empty_bottle() -> void:
	assert_eq(str(Data.item("cerveja_garrafa").get("empty_id", "")), "empty_glass_bottle")
	assert_true(Data.items.has("empty_glass_bottle"), "the empty bottle exists")
