"""Carnaval costumes for assets/data/wardrobe.json (v0.9.0), added by
gen_wardrobe.py (``wardrobe_carnaval.add(globals())``).

The outbreak began at Carnaval: the costumes follow the user's reference
sheets A_carnival_zombies / B_carnival_zombies (passistas with plumes and
sequins, Rei Momo, the pirate, the clowns, the malandro, the red-feather
reveller, the abadá of the street blocos). Overlays are char_carnaval.py.

Every piece is "found_only": zombies in carnival zones wear them
(Appearance.carnival_outfit) and the player finds them (items_carnaval.json,
loot table carnaval_fantasias), but the creation screen does not offer them
(Wardrobe.choices). They name only new items, so no existing item, store or
look changes.

New cover patterns (palette shader): 15 dots (polka dots, sequins; param =
rows apart) and 16 patchwork. Both also use the garment's colours 2, 3 and 4
(the look's pattern_colors).
"""

DOTS, PATCH = 15, 16

# Colour sets ------------------------------------------------------------------
# sequinned bikini [base, sequins]
PAETE = [["#2a52b8", "#f2c21a"], ["#6a2a9a", "#f0a020"], ["#c81e1e", "#f2c21a"], ["#e0559a", "#ecebf2"],
         ["#1f9a4a", "#f2d21a"], ["#e8b818", "#c83a1a"], ["#2e9ad6", "#f2c21a"]]
# abadá [shirt, trim]
ABADA = [["#f2c21a", "#1f3a8a"], ["#f07a1a", "#2a1a10"], ["#8ad02a", "#1a3a1a"], ["#2fb8d8", "#10304a"],
         ["#ee5fa0", "#3a1030"], ["#ecebe6", "#c81e1e"], ["#d82a2a", "#f2efe6"], ["#7a3db8", "#f2c21a"]]
STRIPE = [["#c82828", "#f2efe8"], ["#1e1e22", "#ecebe6"], ["#2a4aa0", "#ecebe6"]]
# [tunic, belt and cuffs, sleeves]
TUNIC = [["#e8dcc0", "#d9a520", "#1f7a78"], ["#ecebe6", "#1a1416", "#ecebe6"], ["#e8dcc0", "#d9a520", "#7a2a9a"]]
BREECH = [["#1f7a78", "#d9a520"], ["#5a2a8a", "#d9a520"], ["#b81c1c", "#d9a520"]]
BLOOMER = [["#c81e1e", "#1a1416"], ["#f2c21a", "#1a1416"], ["#1f9a4a", "#f2efe6"]]
# clown suit [base, dot colours...]
POLKA = [["#f2efe6", "#d82a2a", "#2a5ad8", "#d82a2a", "#3a7ae0"],
         ["#f0c020", "#d82a2a", "#2a5ad8", "#1f9a4a", "#7a3db8"]]
PATCHWORK = [["#f2c21a", "#f0a020", "#d82a2a", "#7a3db8", "#2a6ad8"],
             ["#ee5fa0", "#f0c020", "#2fb8d8", "#7a3db8", "#8ad02a"]]
TALL = [["#ecebe6", "#c8c4bc"], ["#d9a520", "#7a5a18"], ["#3a2a20", "#1a1410"], ["#b81c1c", "#2a1a1a"],
        ["#1e1e22", "#3a3a3a"]]
# high-top sneakers [shoe, sole and trim] (A 1: yellow and purple)
TENIS = [["#e8c020", "#6a3a9a"], ["#ee5fa0", "#f2c21a"], ["#2fb8d8", "#f2c21a"], ["#8ad02a", "#7a3db8"]]
SANDAL = [["#d9a520", "#6b4a32"], ["#c8c8d0", "#4a4a50"], ["#2a52b8", "#2a221c"], ["#c81e1e", "#2a221c"]]

# accessories: sub-part colours (see char_carnaval.py)
# plumes [back, front, band, gems, back 2, back 3, front 2]
PLUMES = {
    "roxo": ["#7a3db8", "#f2c21a", "#d9a520", "#2fa84f", "#8a48c8", "#6a30a8", "#f7d84a"],
    "laranja": ["#f07a1a", "#f2c21a", "#d9a520", "#2fa84f", "#e8401e", "#ee5fa0", "#f7d84a"],
    "rosa": ["#e03cae", "#ee6cc4", "#e0b020", "#7a2aa8", "#e858b8", "#c82e9a", "#f08ad0"],
    "amarelo": ["#f2c21a", "#f7d84a", "#d9a520", "#c8409a", "#e8b010", "#f5cc30", "#f7e070"],
    "vermelho": ["#d8261e", "#f2c21a", "#d9a520", "#2fa84f", "#e85030", "#b81810", "#f7d84a"],
    "arco_iris": ["#e8408a", "#2fb8c8", "#3a2a2a", "#2fa84f", "#2a6ad8", "#f2b01a", "#f2c21a"],
    "verde": ["#1f9a4a", "#f2c21a", "#d9a520", "#2a52b8", "#2fb860", "#178a3a", "#f7d84a"],
}
CREST = ["#d8261e", "#d8261e", "#d9a520", "#2fa84f", "#a81810", "#d8261e", "#d8261e"]


def add(ns):
    """Adds the carnival garments, accessories, items and finds to the
    gen_wardrobe namespace [param ns] (its globals)."""
    N, e, g, a, shell = ns["N"], ns["e"], ns["g"], ns["a"], ns["shell"]
    garments, acc, items, finds = ns["garments"], ns["acc"], ns["items"], ns["finds"]
    T, A, H, S, F, SH, FT = ns["T"], ns["A"], ns["H"], ns["S"], ns["F"], ns["SH"], ns["FT"]
    SOLE, CUFF, BANDS, STRIPES, COLLAR = ns["SOLE"], ns["CUFF"], ns["BANDS"], ns["STRIPES"], ns["COLLAR"]
    code = ns["code"]
    new_g, new_a = [], []

    def cg(gid, slot, pt, en, item, cover, variants, sh=None, **kw):
        sh_kw = {k: kw.pop(k) for k in ("hood", "tails", "collar", "pockets", "over_legs") if k in kw}
        assert gid not in garments, gid
        g(gid, slot, N(pt, en), item, cover, variants, found_only=True, **kw)
        if sh is not None:
            shell(gid, sh, **sh_kw)
        new_g.append(gid)

    def ca(aid, slot, overlay, pt, en, colors, item, **kw):
        assert aid not in acc, aid
        a(aid, slot, overlay, N(pt, en), colors, item=item, found_only=True, **kw)
        new_a.append(aid)

    # ---- passista: sequinned bikini (A 2-3, B 1-2), tall boots, sandals
    cg("carnaval_top_paete", "torso", "Top de paetê", "Sequinned top", "carnaval_top_paete",
       [e(T, 10, 13, DOTS, 2)], PAETE)
    cg("carnaval_tanga_paete", "legs", "Tanga de paetê", "Sequinned bikini bottom", "carnaval_tanga_paete",
       [e(S, 0, 15, DOTS, 2)], PAETE)
    cg("carnaval_botas", "feet", "Botas de passista", "Carnival boots", "carnaval_botas",
       [e(FT, 0, 15, SOLE, 0.6), e(SH, 3, 15, outer=True)], TALL, "boot", collar=False, over_legs=True)
    cg("carnaval_tenis", "feet", "Tênis de bloco", "Carnival high-tops", "carnaval_tenis",
       [e(FT, 0, 15, SOLE, 2), e(SH, 13, 15, outer=True)], TENIS, "sneaker", collar=False)
    cg("carnaval_sandalia", "feet", "Sandália de tiras", "Strappy sandals", "carnaval_sandalia",
       [e(FT, 0, 1, c1=1, c2=1), e(FT, 3, 4, outer=True), e(SH, 15, 15, outer=True)], SANDAL)

    # ---- abadá: the bloco shirt, the most common costume
    cg("carnaval_abada", "torso", "Abadá Bloco dos Aflitos", "Bloco dos Aflitos abadá", "carnaval_abada",
       [e(T, 0, 15), e(A, 0, 6), e(COLLAR, 0, 15, c1=1, c2=1)], ABADA, "shirt", collar=False,
       print="carnaval_aflitos")
    cg("carnaval_abada_regata", "torso", "Abadá Bloco Santa Aurora", "Bloco Santa Aurora tank abadá",
       "carnaval_abada", [e(T, 0, 15)], ABADA, "shirt", collar=False, print="carnaval_aurora")

    # ---- malandro (B 3) and pirate: striped shirt with a white collar
    cg("carnaval_camisa_listrada", "torso", "Camisa listrada de malandro", "Striped malandro shirt",
       "carnaval_camisa_listrada",
       [e(T, 0, 15, STRIPES, 1), e(A, 0, 6, STRIPES, 1), e(COLLAR, 0, 15, c1=1, c2=1)], STRIPE, "shirt",
       collar=False)

    # ---- Rei Momo (A 5): tunic with a gold belt, breeches with gold bands
    cg("carnaval_tunica", "torso", "Túnica de Rei Momo", "Rei Momo tunic", "carnaval_tunica",
       [e(T, 0, 15, SOLE, 1), e(A, 0, 15, c1=2, c2=2), e(H, 0, 15, CUFF, 13, c1=2, c2=1)], TUNIC, "shirt")
    cg("carnaval_calca_momo", "legs", "Calção de Rei Momo", "Rei Momo breeches", "carnaval_calca_momo",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15, BANDS, 1)], BREECH, "pants", collar=False)

    # ---- the red-feather reveller (A 7): striped bloomers to below the knee
    cg("carnaval_bombacha", "legs", "Bombacha listrada", "Striped bloomers", "carnaval_bombacha",
       [e(S, 0, 15, STRIPES, 1), e(F, 0, 15, STRIPES, 1), e(SH, 0, 3, STRIPES, 1)], BLOOMER, "loose",
       collar=False)

    # ---- clowns: polka-dot suit (A 4), patchwork suit (B 4)
    cg("carnaval_palhaco_blusa", "torso", "Blusa de palhaço de bolinhas", "Polka-dot clown top",
       "carnaval_blusa_palhaco", [e(T, 0, 15, DOTS, 4), e(A, 0, 15, DOTS, 4), e(H, 0, 15, DOTS, 4)], POLKA,
       "sweatshirt")
    cg("carnaval_palhaco_calca", "legs", "Calça de palhaço de bolinhas", "Polka-dot clown trousers",
       "carnaval_calca_palhaco", [e(S, 0, 15, DOTS, 4), e(F, 0, 15, DOTS, 4), e(SH, 0, 15, DOTS, 4)], POLKA,
       "loose", collar=False)
    cg("carnaval_retalhos_blusa", "torso", "Blusa de palhaço de retalhos", "Patchwork clown top",
       "carnaval_blusa_palhaco", [e(T, 0, 15, PATCH), e(A, 0, 15, PATCH), e(H, 0, 15, PATCH)], PATCHWORK,
       "sweatshirt")
    cg("carnaval_retalhos_calca", "legs", "Calça de palhaço de retalhos", "Patchwork clown trousers",
       "carnaval_calca_palhaco", [e(S, 0, 15, PATCH), e(F, 0, 15, PATCH), e(SH, 0, 15, PATCH)], PATCHWORK,
       "loose", collar=False)

    # ---- accessories
    band = code(0.045)
    ca("carnaval_esplendor", "head", "carnaval_esplendor", "Esplendor de plumas", "Feather headdress",
       [PLUMES[k] for k in ("roxo", "laranja", "arco_iris", "vermelho", "verde", "rosa")], "carnaval_esplendor",
       hair_clip=band)
    ca("carnaval_esplendor_leque", "head", "carnaval_esplendor_leque", "Esplendor em leque",
       "Feather fan headdress",
       [PLUMES[k] for k in ("rosa", "amarelo", "vermelho", "roxo", "arco_iris")], "carnaval_esplendor",
       hair_clip=band)
    ca("carnaval_penacho", "head", "carnaval_penacho", "Penacho vermelho", "Red feather crest",
       [CREST, PLUMES["amarelo"], PLUMES["verde"]], "carnaval_esplendor", hair_clip=code(0.035))
    ca("carnaval_costeiro", "neck", "carnaval_costeiro", "Costeiro de plumas", "Feathered back piece",
       [PLUMES[k] for k in ("vermelho", "amarelo", "rosa", "roxo", "arco_iris")], "carnaval_costeiro")
    ca("carnaval_coroa", "head", "carnaval_coroa", "Coroa de Rei Momo", "Rei Momo crown",
       [["#e8b820", "#7a5a10", "#d9a520", "#c81e1e"], ["#e0b020", "#4a1a7a", "#d9a520", "#2fa84f"]],
       "carnaval_coroa", hair_clip=code(0.06))
    ca("carnaval_capa", "neck", "carnaval_capa", "Capa de Rei Momo", "Rei Momo cape",
       [["#b81c1c", "#e89a90", "#d9a520", "#d9a520"], ["#5a2a8a", "#efe6cf", "#d9a520", "#d9a520"]],
       "carnaval_capa")
    ca("carnaval_tricornio", "head", "carnaval_tricornio", "Chapéu de pirata", "Pirate hat",
       [["#1c1a1c", "#d9a520", "#f0f0e8"], ["#2a1a14", "#ecebe6", "#f0f0e8"]], "carnaval_tricornio",
       hair_clip=code(0.03))
    ca("carnaval_tapa_olho", "eyes", "carnaval_tapa_olho", "Tapa-olho", "Eye patch", [["#141414"]],
       "carnaval_tapa_olho")
    ca("carnaval_panama", "head", "carnaval_panama", "Chapéu panamá", "Panama hat",
       [["#f0c02a", "#1c2a50"], ["#ecebe0", "#1a1a1a"], ["#e8c860", "#b81c1c"]], "carnaval_chapeu_panama",
       hair_clip=code(0.03))
    ca("carnaval_peruca", "head", "carnaval_peruca", "Peruca de palhaço", "Clown wig",
       [["#d82a1e", "#f0ece4"], ["#f07a1a", "#f0ece4"], ["#2a6ad8", "#f0ece4"]], "carnaval_peruca",
       hair_clip=0.0)
    ca("carnaval_maquiagem", "face", "carnaval_maquiagem", "Pintura de palhaço", "Clown face paint",
       [["#f2efe8", "#d81e1e", "#1a1a1a", "#c81e1e"], ["#ecebe6", "#1a1a1a", "#121212", "#2a2a2a"]],
       "carnaval_maquiagem", hide_beard=True)
    ca("carnaval_gola_palhaco", "neck", "carnaval_gola_palhaco", "Gola de palhaço", "Clown ruff",
       [["#f4f2ee", "#e0ddd5"], ["#f0c020", "#e8b010"]], "carnaval_gola")
    ca("carnaval_mascara", "eyes", "carnaval_mascara", "Máscara de carnaval", "Carnival mask",
       [["#e0b020", "#7a2aa8", "#1a1010", "#2fa84f"], ["#7a2aa8", "#e0b020", "#1a1010", "#ecebe6"],
        ["#c81e1e", "#e0b020", "#1a1010", "#2fa84f"], ["#1f9a4a", "#e0b020", "#1a1010", "#c81e1e"]],
       "carnaval_mascara")
    ca("carnaval_colar_havaiano", "necklace", "carnaval_colar_havaiano", "Colar havaiano", "Flower lei",
       [["#f04a9a", "#f2d21a", "#2f9a3f", "#2f9a3f", "#e8402a", "#ffffff"],
        ["#f07a1a", "#ffffff", "#2f9a3f", "#2f9a3f", "#7a3db8", "#f2d21a"],
        ["#2fb8d8", "#f2d21a", "#2f9a3f", "#2f9a3f", "#ee5fa0", "#ffffff"]], "carnaval_colar_havaiano")

    # ---- items: found clothing -> default look; finds: every look one can be
    for gid in new_g:
        it = garments[gid]["item"]
        items.setdefault(it, {"g": gid})
        finds.setdefault(it, []).append(gid)
    for aid in new_a:
        it = acc[aid]["item"]
        items.setdefault(it, {"a": aid})
        finds.setdefault(it, []).append(aid)
    return new_g, new_a
