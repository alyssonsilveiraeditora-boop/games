extends "res://tests/framework/test_case.gd"
## Carnival costumes (v0.9): Appearance.carnival_outfit() picks a costume
## for a zombie in a carnival zone with the weights in balance_carnaval.json,
## and random_zombie() dresses it in pieces that exist.

const SEED := 2004
const DRAWS := 6000


func _rng(s: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	return rng


func test_same_seed_gives_the_same_costumes() -> void:
	var a := _rng(SEED)
	var b := _rng(SEED)
	for i in 64:
		assert_eq(Appearance.carnival_outfit(a), Appearance.carnival_outfit(b), "draw %d" % i)


func test_every_costume_is_a_carnival_outfit() -> void:
	var rng := _rng(SEED + 1)
	for i in 400:
		var k := Appearance.carnival_outfit(rng)
		assert_true(Appearance.OUTFITS.has(k), k + " is an outfit")
		assert_true(k.begins_with("carnaval_"), k + " is a carnival costume")


func test_the_weights_name_every_costume_and_only_costumes() -> void:
	var raw: Dictionary = Data.bal(Appearance.CARNIVAL_WEIGHTS_KEY, {})
	assert_false(raw.is_empty(), "weights in balance_carnaval.json")
	for k: String in raw:
		assert_true(Appearance.is_carnival(k), k + " is a carnival outfit")
	for k: String in Appearance.OUTFITS:
		if k.begins_with("carnaval_"):
			assert_true(raw.has(k), k + " has a weight")
	for k in ["carnaval_passista_roxo", "carnaval_rei_momo", "carnaval_pirata", "carnaval_palhaco",
			"carnaval_palhaco_retalhos", "carnaval_malandro", "carnaval_pena_vermelha", "carnaval_abada"]:
		assert_true(Appearance.OUTFITS.has(k), k + " (lead API)")


func test_every_piece_of_every_costume_exists_in_its_slot() -> void:
	for k: String in Appearance.OUTFITS:
		if not k.begins_with("carnaval_"):
			continue
		var o: Dictionary = Appearance.OUTFITS[k]
		for slot: String in o:
			var id := str(o[slot][0])
			var d := Wardrobe.def(id)
			assert_false(d.is_empty(), "%s: %s exists" % [k, id])
			assert_eq(str(d.get("slot", "")), slot, "%s: %s is worn in %s" % [k, id, slot])
			var v := int(o[slot][1])
			assert_true(v == -1 or (v >= 0 and v < Wardrobe.variants(id).size()),
				"%s: %s colour set %d" % [k, id, v])
			if Wardrobe.def(id).has("overlay"):
				var sheet := str(d["overlay"])
				var sfx := "_f" if slot in Wardrobe.TORSO_SLOTS else ""
				assert_true(Data.chars_meta.get("layers", {}).has(sheet + sfx + "_stand"), sheet + " is drawn")


func test_weights_are_respected_over_many_draws() -> void:
	var w := Appearance.carnival_weights()
	var total := 0.0
	for k: String in w:
		total += float(w[k])
	var count := {}
	var rng := _rng(SEED + 2)
	for i in DRAWS:
		var k := Appearance.carnival_outfit(rng)
		count[k] = int(count.get(k, 0)) + 1
	for k: String in w:
		var p := float(w[k]) / total
		var got := float(count.get(k, 0)) / DRAWS
		# 5 standard deviations of a binomial share: never fails by chance with this seed
		var tol := 5.0 * sqrt(p * (1.0 - p) / DRAWS) + 0.002
		assert_true(absf(got - p) <= tol, "%s: %.3f drawn, %.3f expected" % [k, got, p])
	assert_true(int(count.get("carnaval_abada", 0)) > int(count.get("carnaval_malandro", 0)),
		"the abadá is the most common costume")
	var rarest := ""
	for k: String in w:
		if rarest == "" or float(w[k]) < float(w[rarest]):
			rarest = k
	assert_eq(rarest, "carnaval_rei_momo", "Rei Momo is the rarest")


func test_a_costumed_zombie_wears_its_costume() -> void:
	var z := Appearance.random_zombie(_rng(SEED + 3), "carnaval_rei_momo")
	var wear: Dictionary = z["wear"]
	assert_eq(str(z["sex"]), "m", "Rei Momo is a man")
	assert_eq(str(wear["head"]["g"]), "carnaval_coroa", "crown")
	assert_eq(str(wear["neck"]["g"]), "carnaval_capa", "cape")
	assert_eq(str(wear["torso"]["g"]), "carnaval_tunica", "tunic")
	assert_false(wear.has("torso_outer"), "no jacket over a costume")
	for i in 20:
		var p := Appearance.random_zombie(_rng(SEED + 10 + i), "carnaval_passista_rosa")
		assert_eq(str(p["sex"]), "f", "the pink passista is a woman")
		assert_eq(str(p["beard"]), "none", "without a beard")
		assert_eq(str(p["wear"]["head"]["g"]), "carnaval_esplendor_leque", "feather fan")
		assert_false((p["wear"] as Dictionary).has("torso_outer"), "no jacket")


func test_random_colour_sets_come_from_the_piece() -> void:
	var seen := {}
	for i in 40:
		var z := Appearance.random_zombie(_rng(SEED + 100 + i), "carnaval_abada")
		var e: Dictionary = z["wear"]["torso"]
		assert_eq(str(e["g"]), "carnaval_abada", "abadá")
		seen[str(e["c"][0])] = true
	assert_true(seen.size() >= 4, "abadás in many colours (%d)" % seen.size())


func test_costumes_stay_brighter_than_everyday_clothes() -> void:
	var d := Appearance.carnival_dirt()
	assert_true(d.x >= 0.0 and d.x <= d.y, "dirt range")
	assert_true(d.y < Appearance.DIRT.y, "less grime than everyday clothes")
	var g := Appearance.carnival_gore()
	assert_true(g.x >= 0.0 and g.x <= g.y and g.y < Appearance.GORE.y, "less blood than on other zombies")
	for i in 20:
		var z := Appearance.random_zombie(_rng(SEED + 200 + i), "carnaval_palhaco")
		assert_true(float(z["gore"]) >= g.x - 0.0001 and float(z["gore"]) <= g.y + 0.0001,
			"gore %.3f in the carnival range" % float(z["gore"]))


func test_ordinary_outfits_are_unchanged() -> void:
	# the carnival branch must not touch the other outfits
	var a := Appearance.random_zombie(_rng(7), "police")
	assert_eq(str(a["wear"]["torso"]["g"]), "uniform_shirt", "police shirt")
	assert_eq(str(a["wear"]["head"]["g"]), "cap", "police cap")
	assert_false(Appearance.is_carnival("police"), "police is not a costume")
	assert_false(Appearance.is_carnival(""), "no outfit")
