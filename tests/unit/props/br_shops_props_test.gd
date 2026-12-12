extends "res://tests/framework/test_case.gd"
## v0.9 Brazilian props (beach, feira, food carts, padaria, boteco and the
## storefront signs, built by tools/asset-pipeline/env_props_v9.py): every id
## the level builder places is in the props atlas with the footprint and
## rotation count it was modelled for, and has a pt_BR and an English name.

## id -> [rotations, footprint x, footprint y] of the r0 frame, as modelled
## in env_props_v9.py (the contract handed to the level builder).
const SPEC := {
	"quiosque_praia": [4, 2, 2], "quiosque_sape": [4, 2, 2], "guarda_sol_mesa": [1, 1, 1],
	"guarda_sol": [1, 1, 1], "espreguicadeira": [4, 1, 2], "pranchas_surf": [4, 1, 1],
	"rede_volei": [4, 1, 3], "tree_coqueiro": [1, 1, 1], "tree_coqueiro_jovem": [1, 1, 1],
	"posto_salva_vidas": [4, 2, 2], "chuveiro_praia": [4, 1, 1], "isopor": [1, 1, 1],
	"barraca_frutas": [4, 2, 1], "barraca_verduras": [4, 2, 1], "barraca_vermelha": [4, 2, 1],
	"barraca_pastel": [4, 2, 1], "barraca_bebidas": [4, 2, 1], "caixotes_frutas": [4, 1, 1],
	"carrinho_lanche": [4, 1, 1], "carrinho_salgados": [4, 1, 1], "carrinho_pipoca": [4, 1, 1],
	"vitrine_paes": [4, 2, 1], "estufa_salgados": [4, 1, 1], "cesto_paes": [4, 1, 1],
	"balcao_padaria": [4, 2, 1], "balcao_boteco": [4, 2, 1], "prateleira_garrafas": [4, 2, 1],
	"mesa_plastico": [1, 1, 1], "mesa_plastico_vermelha": [1, 1, 1], "cadeira_plastico": [4, 1, 1],
	"banqueta": [1, 1, 1], "engradado_cerveja": [1, 1, 1], "engradado_amarelo": [1, 1, 1],
	"barril_chope": [1, 1, 1], "geladeira_bebidas": [4, 1, 1], "mesa_sinuca": [4, 2, 1],
	"toldo_padaria": [4, 2, 1], "toldo_boteco": [4, 2, 1],
}


## The footprint a frame of rotation [param r] must report: odd rotations
## swap the r0 footprint.
func expected_foot(spec: Array, r: int) -> Array:
	return [int(spec[1]), int(spec[2])] if r % 2 == 0 else [int(spec[2]), int(spec[1])]


func test_spec_names_one_coconut_palm_per_tree_prefix() -> void:
	# The contract names both palms with the tree_ prefix the level builder
	# asked for. Chopping is not implied: src/systems/gathering.gd only fells
	# the ids listed in its TREES constant.
	for id: String in ["tree_coqueiro", "tree_coqueiro_jovem"]:
		assert_true(SPEC.has(id), "%s is in the contract" % id)
		assert_true(id.begins_with("tree_"), "%s starts with tree_" % id)


func test_every_prop_is_in_the_atlas_with_its_rotations() -> void:
	for id: String in SPEC.keys():
		var meta: Dictionary = Data.props_meta.get(id, {})
		assert_false(meta.is_empty(), "%s is in props.json" % id)
		if meta.is_empty():
			continue
		var spec: Array = SPEC[id]
		assert_eq(int(meta.get("rotations", 0)), int(spec[0]), "%s rotations" % id)
		assert_eq((meta.get("frames", []) as Array).size(), int(spec[0]), "%s frame count" % id)


func test_every_frame_has_its_footprint_and_pixels() -> void:
	for id: String in SPEC.keys():
		var frames: Array = (Data.props_meta.get(id, {}) as Dictionary).get("frames", [])
		for r in frames.size():
			var fr: Dictionary = frames[r]
			var foot: Array = fr.get("foot", [])
			assert_eq([int(foot[0]), int(foot[1])], expected_foot(SPEC[id], r), "%s r%d footprint" % [id, r])
			var rect: Array = fr.get("rect", [0, 0, 0, 0])
			assert_true(int(rect[2]) > 0 and int(rect[3]) > 0, "%s r%d has a non-empty sprite" % [id, r])


func test_every_prop_has_a_name_in_both_languages() -> void:
	var saved := Data.locale
	for id: String in SPEC.keys():
		var key := "prop_" + id
		Data.locale = "pt_BR"
		var pt := Data.t(key)
		Data.locale = "en"
		var en := Data.t(key)
		assert_true(pt != key and not pt.is_empty(), "%s has a pt_BR name" % id)
		assert_true(en != key and not en.is_empty(), "%s has an English name" % id)
		assert_true(pt != en, "%s names differ between pt_BR and en" % id)
	Data.locale = saved
