extends "res://tests/framework/test_case.gd"
## v0.9 Brazilian environment art (favela, street, metro, Carnaval): every
## frame, prop, decal and name the lead places by id is in the shipped atlases
## with the contracted footprint and rotations. Ids are the contract of
## tools/asset-pipeline/env_floors.py, env_walls.py, env_props_v8.py, env_fx.py.

## Wall materials that carry the full <mat>_<n|w>_<piece> set.
const WALL_MATS := ["tijolo_baiano", "reboco_amarelo", "reboco_azul", "reboco_rosa", "reboco_verde_agua", "trem"]
const WALL_PIECES := ["plain", "window", "window_broken", "window_open", "door_frame"]
const ROOFS := ["laje", "fibrocimento", "zinco", "trem_teto", "trem_teto_liso"]
const FLOORS := ["trilho_x_0", "trilho_x_1", "trilho_y_0", "trilho_y_1", "trilho_cruz_x", "trilho_cruz_y",
	"brita_0", "brita_1", "plataforma_0", "plataforma_1", "plataforma_2", "plataforma_borda_n",
	"plataforma_borda_e", "plataforma_borda_s", "plataforma_borda_w", "piso_vermelhao_0", "piso_vermelhao_1",
	"contrapiso_0", "contrapiso_1", "beco_0", "beco_1", "beco_2", "beco_y_0", "beco_y_1", "beco_y_2",
	"beco_liso_0", "beco_liso_1"]
## Decals in assets/sprites/fx: base name -> variant count (same 32x16 size as blood_0).
const DECALS := {"confete": 4, "latinhas": 2}
## Prop id -> [rotations, footprint x, footprint y] at rotation 0.
const PROPS := {
	"caixa_dagua_suporte": [1, 1, 1], "caixa_dagua": [1, 1, 1], "escada_laje": [4, 1, 2],
	"poste_eletrico": [4, 1, 1], "poste_curvo": [4, 1, 1], "barreira_listrada": [4, 2, 1],
	"barreira_laranja": [4, 2, 1], "tijolos_pilha": [2, 1, 1], "sacos_lixo": [1, 1, 1],
	"monte_areia": [1, 1, 1], "conteiner_lixo": [4, 1, 1], "varal": [4, 1, 2], "lona": [4, 2, 1],
	"antena_parabolica": [4, 1, 1], "cavalete_obra": [4, 1, 1], "grade_contencao": [4, 1, 1],
	"lixeira_aramada": [1, 1, 1], "lixeira_verde": [1, 1, 1], "banco_concreto": [2, 1, 1],
	"floreira": [1, 1, 1], "tambor_transito": [1, 1, 1], "tampa_bueiro": [1, 1, 1],
	"grelha_bueiro": [2, 1, 1], "orelhao": [4, 1, 1], "catraca": [4, 1, 1], "placa_metro": [4, 2, 1],
	"placa_estacao": [4, 2, 1], "cobertura_estacao": [4, 2, 1], "bilheteria": [4, 2, 1],
	"banco_estacao": [4, 2, 1], "grade_plataforma": [4, 1, 1], "caixa_som": [4, 1, 1],
	"mascara_gigante": [4, 1, 1], "faixa_carnaval": [4, 1, 1],
}


## Names in [param names] missing from the "frames" of [param meta].
func _missing(meta: Dictionary, names: Array) -> Array:
	var frames: Dictionary = meta.get("frames", {})
	var out: Array = []
	for n: String in names:
		if not frames.has(n):
			out.append(n)
	return out


func test_calcadao_has_a_full_4x4_period_along_both_axes() -> void:
	var names: Array = []
	for axis in ["x", "y"]:
		for i in 4:
			for j in 4:
				names.append("calcadao_%s_p%d%d" % [axis, i, j])
	assert_eq(_missing(Data.floors_meta, names), [], "calçadão frames")


func test_track_platform_and_favela_floors_exist() -> void:
	assert_eq(_missing(Data.floors_meta, FLOORS), [], "floor frames")


func test_every_wall_material_has_both_orientations_and_all_pieces() -> void:
	var names: Array = []
	for mat: String in WALL_MATS:
		for o in ["n", "w"]:
			for piece: String in WALL_PIECES:
				names.append("%s_%s_%s" % [mat, o, piece])
	assert_eq(_missing(Data.walls_meta, names), [], "wall frames")


func test_train_fronts_iron_fence_gates_and_overlays_exist() -> void:
	var names: Array = []
	for o in ["n", "w"]:
		names.append_array(["trem_frente_%s" % o, "trem_frente_%s_a" % o, "trem_frente_%s_b" % o,
			"grade_ferro_%s" % o, "grade_ferro_%s_gate_closed" % o, "grade_ferro_%s_gate_open" % o,
			"pilar_%s_0" % o, "pilar_%s_1" % o, "grade_janela_%s" % o])
		# Every graffiti frame the renderer picks from.
		for i in WorldRenderer.GRAFFITI_FRAMES:
			names.append("pichacao_%s_%d" % [o, i])
	assert_eq(_missing(Data.walls_meta, names), [], "wall extra frames")


func test_roofs_exist() -> void:
	assert_eq(_missing(Data.roofs_meta, ROOFS), [], "roof frames")


func test_props_have_the_contracted_rotations_and_footprints() -> void:
	for id: String in PROPS.keys():
		var p: Dictionary = Data.props_meta.get(id, {})
		assert_false(p.is_empty(), "prop %s is in props.json" % id)
		if p.is_empty():
			continue
		var want: Array = PROPS[id]
		assert_eq(int(p.get("rotations", 0)), int(want[0]), "%s rotations" % id)
		var frames: Array = p.get("frames", [])
		assert_eq(frames.size(), int(want[0]), "%s frame count" % id)
		var foot: Array = (frames[0] as Dictionary).get("foot", [])
		assert_eq([int(foot[0]), int(foot[1])], [int(want[1]), int(want[2])], "%s footprint" % id)
		if frames.size() > 1:
			var f1: Array = (frames[1] as Dictionary).get("foot", [])
			assert_eq([int(f1[0]), int(f1[1])], [int(want[2]), int(want[1])], "%s footprint turned" % id)


func test_props_have_names_in_both_languages() -> void:
	for id: String in PROPS.keys():
		var entry: Variant = Data.strings.get("prop_" + id)
		assert_true(entry is Dictionary, "prop_%s string" % id)
		if entry is Dictionary:
			assert_true(str((entry as Dictionary).get("en", "")) != "", "prop_%s en" % id)
			assert_true(str((entry as Dictionary).get("pt_BR", "")) != "", "prop_%s pt_BR" % id)


func test_decals_load_at_the_blood_decal_size() -> void:
	var blood := Data.tex("res://assets/sprites/fx/blood_0.png")
	assert_true(blood != null, "blood_0 reference decal")
	for base: String in DECALS.keys():
		for k in int(DECALS[base]):
			var t := Data.tex("res://assets/sprites/fx/%s_%d.png" % [base, k])
			assert_true(t != null, "%s_%d loads" % [base, k])
			if t != null and blood != null:
				assert_eq(t.get_size(), blood.get_size(), "%s_%d size" % [base, k])
