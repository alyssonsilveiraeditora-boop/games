"""Author script for assets/data/wardrobe.json (v0.7.2).

Run: python3 tools/asset-pipeline/gen_wardrobe.py assets/data/wardrobe.json

Garments follow the user's two clothing sheets (basic clothes and
streetwear). Each garment paints the body (cover) and draws a clothing
shell for volume ("shell", see char_shells.py); chest and thigh prints are
images in assets/sprites/prints (gen_prints.py). Brand pieces keep their
style and colours; only the logo and the name are changed a little, as
the user asked.
"""
import json, sys

T, A, H, P, S, F = 3, 4, 5, 6, 7, 8          # torso, upper arm, forearm, hand, hips, thigh
SH, FT = 9, 10                               # shin, foot
SOLID, PLAID, CAMO, STRIPES, BANDS, OPEN, SIDE, SOLE, PRINT, CUFF, POCKET = range(11)
YOKE, KANGAROO, BLOCK, PLACKET = 11, 12, 13, 14
HOOD, TAILS, COLLAR, POCKETS = 12, 13, 14, 15     # shell-only parts (char_shells.EXTRA_V)
NONE = "none"

def N(pt, en): return {"pt_BR": pt, "en": en}

def e(part, v0, v1, pat=SOLID, w=0, outer=False, swap=False, c1=None, c2=None):
    """[part, v_from, v_to, pattern, param, outer, colour index, colour index 2]"""
    a, b = (1, 0) if swap else (0, 1)
    return [part, v0, v1, pat, w, 1 if outer else 0, a if c1 is None else c1, b if c2 is None else c2]

# colour sets ------------------------------------------------------------------
BASIC = [["#d9d6cc", "#2b2b2e"], ["#2b2b2e", "#d9d6cc"], ["#7a7d6a", "#4a4c40"], ["#2f3a4a", "#d9d6cc"],
         ["#7a2f2a", "#e0d8c8"], ["#3d5a5e", "#d9d6cc"], ["#8a8170", "#3a342c"], ["#5b4636", "#c9b99a"],
         ["#6b5d7a", "#e0d8c8"], ["#b8893a", "#2b2b2e"], ["#9a3a5a", "#efe6da"], ["#3e6b3a", "#e0d8c8"]]
PLAIDS = [["#7a2f2a", "#1f1c1a"], ["#2f4a6e", "#1c1f24"], ["#3e5a3a", "#1f1c1a"], ["#8a6a2a", "#2a221c"],
          ["#6b6b70", "#1f1f22"], ["#9a8a62", "#4a2a24"]]
DENIM = [["#3e4a5a", "#c9b99a"], ["#2a3240", "#b89a6a"], ["#6a7c90", "#d9d6cc"], ["#2b2b2e", "#8a8a80"],
         ["#8a8478", "#3a342c"], ["#5a5f4a", "#c9b99a"]]
OUTER = [["#3a2e28", NONE], ["#4f6170", NONE], ["#5d6b4a", NONE], ["#2b2b2e", NONE], ["#7a2f2a", NONE],
         ["#8a7a5a", NONE], ["#2f3a4a", NONE], ["#6a6a66", NONE]]
CAMOS = [["#5a5f44", "#2f3326"], ["#8a7a5a", "#5a4a36"], ["#6b6b66", "#3a3a3a"], ["#4a5a6e", "#2a3240"]]
SHOE = [["#e6e2d8", "#d8d4cc"], ["#2b2b2e", "#e6e2d8"], ["#7a2f2a", "#e6e2d8"], ["#2f3a4a", "#e6e2d8"],
        ["#8a8a80", "#3a3a3a"], ["#3e6b3a", "#e6e2d8"]]
BOOT = [["#5a4a3a", "#2a221c"], ["#6b4a32", "#2a221c"], ["#2e2e2c", "#1a1a1a"], ["#8a7050", "#3a2e24"],
        ["#3a4a3a", "#1f241f"]]
GLOVE = [["#3a2e28", "#2a221c"], ["#2b2b2e", "#1a1a1a"], ["#9a8a62", "#6a5a3a"], ["#6b5a5a", "#4a3a3a"],
         ["#4f553e", "#2f3326"]]

garments = {}
def g(id, slot, name, item, cover, variants, **kw):
    garments[id] = dict(slot=slot, name=name, item=item, cover=cover, variants=variants, **kw)

# torso (inner layer) ---------------------------------------------------------
g("tshirt", "torso", N("Camiseta", "T-shirt"), "tshirt", [e(T, 0, 15), e(A, 0, 6)], BASIC)
g("tshirt_print", "torso", N("Camiseta estampada", "Graphic tee"), "tshirt",
  [e(T, 0, 15, PRINT), e(A, 0, 6)], BASIC)
g("tshirt_stripe", "torso", N("Camiseta listrada", "Striped tee"), "tshirt",
  [e(T, 0, 15, STRIPES, 1), e(A, 0, 6, STRIPES, 1)], BASIC)
g("jersey", "torso", N("Camisa de time", "Sports jersey"), "tshirt",
  [e(T, 0, 15, SIDE, 0.6), e(A, 0, 6, CUFF, 5)], BASIC)
g("polo", "torso", N("Camisa polo", "Polo shirt"), "tshirt", [e(T, 0, 15, CUFF, 15), e(A, 0, 6, CUFF, 6)], BASIC)
g("tank_top", "torso", N("Regata", "Tank top"), "tshirt", [e(T, 0, 15)], BASIC)
g("crop_top", "torso", N("Cropped", "Crop top"), "tshirt", [e(T, 7, 15), e(A, 0, 5)], BASIC)
g("longsleeve", "torso", N("Manga longa", "Long sleeve"), "longsleeve_shirt",
  [e(T, 0, 15), e(A, 0, 15), e(H, 0, 15)], BASIC)
g("button_shirt", "torso", N("Camisa social", "Button-up shirt"), "longsleeve_shirt",
  [e(T, 0, 15, OPEN, 0.5), e(A, 0, 15), e(H, 0, 15, CUFF, 14)], BASIC)
g("flannel", "torso", N("Camisa xadrez", "Flannel shirt"), "flannel_shirt",
  [e(T, 0, 15, PLAID), e(A, 0, 15, PLAID), e(H, 0, 15, PLAID)], PLAIDS)
g("hoodie", "torso", N("Moletom", "Hoodie"), "hoodie",
  [e(T, 0, 15, POCKET, 1), e(A, 0, 15), e(H, 0, 15, CUFF, 14)], BASIC)
g("sweater", "torso", N("Suéter", "Sweater"), "wool_sweater",
  [e(T, 0, 15, BANDS, 9), e(A, 0, 15), e(H, 0, 15, CUFF, 14)], BASIC)
g("scrubs_top", "torso", N("Jaleco hospitalar", "Scrubs top"), "scrubs_top",
  [e(T, 0, 15, PRINT), e(A, 0, 6)], [["#5a7a7a", "#4a6868"], ["#4a5f8a", "#3a4f7a"], ["#7a5a8a", "#6a4a7a"],
                                     ["#d9d6cc", "#c0bcb2"]])
g("uniform_shirt", "torso", N("Camisa de uniforme", "Uniform shirt"), "police_shirt",
  [e(T, 0, 15, PRINT), e(A, 0, 15), e(H, 0, 15)],
  [["#3b4656", "#c9a43a"], ["#2b2b2e", "#c9a43a"], ["#8a7a5a", "#3a342c"], ["#d9d6cc", "#2f3a4a"]])
g("camo_shirt", "torso", N("Camisa camuflada", "Camo shirt"), "longsleeve_shirt",
  [e(T, 0, 15, CAMO), e(A, 0, 15, CAMO), e(H, 0, 15, CAMO)], CAMOS)

# torso_outer (outer layer) ---------------------------------------------------
LS = lambda pat=SOLID, w=0: [e(A, 0, 15, pat, w, outer=True), e(H, 0, 15, pat, w, outer=True)]
g("jacket", "torso_outer", N("Jaqueta aberta", "Open jacket"), "leather_jacket",
  [e(T, 0, 15, OPEN, 1.5, outer=True)] + LS(), OUTER)
g("jacket_closed", "torso_outer", N("Jaqueta fechada", "Zipped jacket"), "windbreaker",
  [e(T, 0, 15, OPEN, 0.3, outer=True)] + LS(CUFF, 14),
  [[c[0], "#1f1f1f"] for c in OUTER])
g("denim_jacket", "torso_outer", N("Jaqueta jeans", "Denim jacket"), "denim_jacket",
  [e(T, 0, 15, OPEN, 1.5, outer=True)] + LS(CUFF, 14), [[c[0], NONE] for c in DENIM])
g("varsity", "torso_outer", N("Jaqueta college", "Varsity jacket"), "denim_jacket",
  [e(T, 0, 15, PLACKET, 15, outer=True, swap=False), e(A, 0, 15, SOLID, 0, outer=True, swap=True),
   e(H, 0, 15, CUFF, 14, outer=True, swap=True)],
  [["#7a2f2a", "#e0d8c8"], ["#2f3a4a", "#d9d6cc"], ["#2b2b2e", "#b8893a"], ["#3e6b3a", "#e0d8c8"]])
g("puffer_vest", "torso_outer", N("Colete acolchoado", "Puffer vest"), "windbreaker",
  [e(T, 0, 15, STRIPES, 2, outer=True)], [[c[0], "#1f1f1f"] for c in OUTER])
g("puffer", "torso_outer", N("Jaqueta acolchoada", "Puffer jacket"), "winter_coat",
  [e(T, 0, 15, STRIPES, 2, outer=True)] + LS(STRIPES, 2), [[c[0], "#1f1f1f"] for c in OUTER])
g("hoodie_zip", "torso_outer", N("Moletom aberto", "Zip hoodie"), "hoodie",
  [e(T, 0, 15, OPEN, 1.2, outer=True)] + LS(CUFF, 14), [[c[0], NONE] for c in BASIC])
g("camo_jacket", "torso_outer", N("Jaqueta camuflada", "Camo jacket"), "windbreaker",
  [e(T, 0, 15, CAMO, outer=True)] + LS(CAMO), CAMOS)
g("coat", "torso_outer", N("Casaco longo", "Long coat"), "winter_coat",
  [e(T, 0, 15, OPEN, 0.4, outer=True), e(S, 0, 15, OPEN, 0.4, outer=True), e(F, 0, 7, OPEN, 0.4, outer=True)] + LS(),
  [[c[0], "#1f1f1f"] for c in OUTER])
g("trench", "torso_outer", N("Sobretudo", "Trench coat"), "winter_coat",
  [e(T, 0, 15, OPEN, 1.2, outer=True), e(S, 0, 15, OPEN, 1.2, outer=True), e(F, 0, 11, OPEN, 1.2, outer=True)] + LS(),
  [["#8a7a5a", NONE], ["#2b2b2e", NONE], ["#5b4636", NONE], ["#6a6a66", NONE]])
g("lab_coat", "torso_outer", N("Jaleco", "Lab coat"), "scrubs_top",
  [e(T, 0, 15, OPEN, 2.0, outer=True), e(S, 0, 15, OPEN, 2.0, outer=True), e(F, 0, 9, OPEN, 2.0, outer=True)] + LS(),
  [["#e6e2d8", NONE], ["#d0dcd8", NONE]])
g("raincoat", "torso_outer", N("Capa de chuva", "Raincoat"), "raincoat",
  [e(T, 0, 15, OPEN, 0.3, outer=True), e(S, 0, 15, OPEN, 0.3, outer=True), e(F, 0, 8, OPEN, 0.3, outer=True)] + LS(),
  [["#c9a43a", "#8a7020"], ["#3e6b3a", "#2a4a28"], ["#2f3a4a", "#1f2633"], ["#9a3a2a", "#6a2a1e"]])
g("firefighter_coat", "torso_outer", N("Casaco de bombeiro", "Turnout coat"), "firefighter_jacket",
  [e(T, 0, 15, BANDS, 3, outer=True), e(S, 0, 15, outer=True), e(F, 0, 6, BANDS, 1, outer=True)] + LS(BANDS, 8),
  [["#6b5a3a", "#d8d070"], ["#2b2b2e", "#d8d070"], ["#8a3a2a", "#d8d070"]])

# legs (inner layer) ----------------------------------------------------------
LEG = lambda pat=SOLID, w=0: [e(S, 0, 15), e(F, 0, 15, pat, w), e(SH, 0, 15, pat, w)]
g("jeans", "legs", N("Calça jeans", "Jeans"), "jeans", LEG(), DENIM)
g("pants", "legs", N("Calça social", "Trousers"), "jeans", LEG(),
  [["#2b2b2e", NONE], ["#3a3a3c", NONE], ["#4b4436", NONE], ["#8a8170", NONE], ["#2c3648", NONE]])
g("cargo", "legs", N("Calça cargo", "Cargo pants"), "cargo_pants", [e(S, 0, 15), e(F, 0, 15, POCKET, 6), e(SH, 0, 15)],
  [["#5d5f48", "#4a4c3a"], ["#8a7a5a", "#6a5a40"], ["#2b2b2e", "#1f1f1f"], ["#6b6b66", "#4a4a46"]])
g("camo_pants", "legs", N("Calça camuflada", "Camo pants"), "cargo_pants", LEG(CAMO), CAMOS)
g("sweatpants", "legs", N("Calça de moletom", "Sweatpants"), "sweatpants", LEG(SIDE, 0.6),
  [["#6a6a66", "#d9d6cc"], ["#2b2b2e", "#d9d6cc"], ["#2f3a4a", "#d9d6cc"], ["#7a2f2a", "#e0d8c8"]])
g("uniform_pants", "legs", N("Calça de uniforme", "Uniform pants"), "police_pants", LEG(SIDE, 0.4),
  [["#2e3440", "#1f2430"], ["#2b2b2e", "#7a2f2a"], ["#8a7a5a", "#6a5a40"]])
g("scrubs_pants", "legs", N("Calça hospitalar", "Scrubs pants"), "scrubs_pants", LEG(),
  [["#5a7a7a", NONE], ["#4a5f8a", NONE], ["#7a5a8a", NONE], ["#d9d6cc", NONE]])
g("leggings", "legs", N("Legging", "Leggings"), "sweatpants", [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 12)],
  [["#2b2b2e", NONE], ["#3d3a4a", NONE], ["#5a3a4a", NONE], ["#4a5a6e", NONE]])
g("bermuda", "legs", N("Bermuda", "Long shorts"), "shorts", [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 2)],
  DENIM + [["#7a6e5a", NONE], ["#5d5f48", NONE]])
g("shorts", "legs", N("Short", "Shorts"), "shorts", [e(S, 0, 15), e(F, 0, 8)],
  DENIM + [["#7a6e5a", NONE], ["#2f3a4a", NONE], ["#7a2f2a", NONE]])
g("sport_shorts", "legs", N("Short esportivo", "Sport shorts"), "shorts", [e(S, 0, 15), e(F, 0, 8, SIDE, 0.6)],
  [["#2b2b2e", "#d9d6cc"], ["#2f3a4a", "#d9d6cc"], ["#7a2f2a", "#e0d8c8"], ["#3e6b3a", "#e0d8c8"]])

# feet ------------------------------------------------------------------------
g("sneakers", "feet", N("Tênis", "Sneakers"), "sneakers", [e(FT, 0, 15, SOLE, 2)], SHOE)
g("high_tops", "feet", N("Tênis cano alto", "High-tops"), "sneakers",
  [e(FT, 0, 15, SOLE, 2), e(SH, 13, 15, outer=True)], SHOE)
g("dress_shoes", "feet", N("Sapato social", "Dress shoes"), "sneakers", [e(FT, 0, 15, SOLE, 1)],
  [["#2a221c", "#1a1612"], ["#5a3a24", "#2a1a12"], ["#1a1a1a", "#101010"]])
g("boots", "feet", N("Bota", "Boots"), "hiking_boots", [e(FT, 0, 15, SOLE, 2), e(SH, 12, 15, outer=True)], BOOT)
g("work_boots", "feet", N("Botina", "Work boots"), "work_boots", [e(FT, 0, 15, SOLE, 2), e(SH, 13, 15, outer=True)], BOOT)
g("combat_boots", "feet", N("Coturno", "Combat boots"), "combat_boots",
  [e(FT, 0, 15, SOLE, 2), e(SH, 9, 15, outer=True)], [["#2e2e2c", "#1a1a1a"], ["#6b5a40", "#2a221c"], ["#4a3a2a", "#1a1612"]])
g("rubber_boots", "feet", N("Galocha", "Rubber boots"), "rubber_boots",
  [e(FT, 0, 15, SOLE, 1), e(SH, 5, 15, outer=True)], [["#3a4a3a", "#1f241f"], ["#c9a43a", "#4a3a1a"], ["#2b2b2e", "#1a1a1a"],
                                                       ["#7a2f2a", "#3a1a1a"]])
g("flip_flops", "feet", N("Chinelo", "Flip-flops"), "flip_flops", [e(FT, 0, 1)],
  [["#4f6170", NONE], ["#2b2b2e", NONE], ["#c9a43a", NONE], ["#7a2f2a", NONE]])

# hands -----------------------------------------------------------------------
g("gloves", "hands", N("Luvas", "Gloves"), "leather_gloves", [e(P, 0, 15)], GLOVE)
g("work_gloves", "hands", N("Luvas de trabalho", "Work gloves"), "work_gloves", [e(P, 0, 15, SOLE, 3)],
  [["#9a8a62", "#6a5a3a"], ["#6b6b66", "#3a3a3a"], ["#c9a43a", "#3a3a3a"]])
g("fingerless", "hands", N("Luvas sem dedos", "Fingerless gloves"), "leather_gloves", [e(P, 0, 9)], GLOVE)

# accessories (overlays; colours per sub-part: main, second, detail, metal) ---
acc = {}
def a(id, slot, overlay, name, colors, **kw):
    acc[id] = dict(slot=slot, overlay=overlay, name=name, colors=colors, **kw)

HATS = [["#2f3a4a", "#d9d6cc", "#d9d6cc", "#8a8a80"], ["#2b2b2e", "#2b2b2e", "#d9d6cc", "#8a8a80"],
        ["#7a2f2a", "#d9d6cc", "#d9d6cc", "#8a8a80"], ["#5a5f4a", "#3a3c30", "#c9b99a", "#8a8a80"],
        ["#d9d6cc", "#2f3a4a", "#2f3a4a", "#8a8a80"], ["#3e6b3a", "#e0d8c8", "#e0d8c8", "#8a8a80"]]
code = lambda u: round((u + 0.35) / 0.6, 3)    # head-local height -> hair clip code
a("cap", "head", "cap", N("Boné", "Cap"), HATS, hair_clip=code(0.03))
a("cap_flat", "head", "cap_flat", N("Boné aba reta", "Flat-brim cap"), HATS, hair_clip=code(0.03))
a("cap_trucker", "head", "cap_trucker", N("Boné de tela", "Trucker cap"), HATS, hair_clip=code(0.03))
a("beanie", "head", "beanie", N("Gorro", "Beanie"),
  [["#2b2b2e", "#3a3a3c", "#d9d6cc", "#8a8a80"], ["#7a2f2a", "#6a2622", "#d9d6cc", "#8a8a80"],
   ["#5a5f4a", "#4a4c3a", "#d9d6cc", "#8a8a80"], ["#c9a43a", "#a8882a", "#2b2b2e", "#8a8a80"],
   ["#2f3a4a", "#26303e", "#d9d6cc", "#8a8a80"]], hair_clip=code(0.0))
a("hat_bucket", "head", "hat_bucket", N("Chapéu bucket", "Bucket hat"), HATS, hair_clip=code(0.02))
a("hat_wide", "head", "hat_wide", N("Chapéu de aba larga", "Wide-brim hat"),
  [["#5b4636", "#2a221c", "#c9b99a", "#8a8a80"], ["#2b2b2e", "#1a1a1a", "#7a2f2a", "#8a8a80"],
   ["#8a7a5a", "#3a342c", "#d9d6cc", "#8a8a80"]], hair_clip=code(0.028))
a("hat_straw", "head", "hat_straw", N("Chapéu de palha", "Straw hat"),
  [["#c9b070", "#7a2f2a", "#2b2b2e", "#8a8a80"], ["#c9b070", "#2b2b2e", "#2b2b2e", "#8a8a80"]], hair_clip=code(0.03))
a("hood_up", "head", "hood_up", N("Capuz", "Hood"),
  [[c[0], c[0], "#d9d6cc", "#8a8a80"] for c in BASIC[:8]], hair_clip=code(-0.03))
a("bandana_head", "head", "bandana_head", N("Bandana na cabeça", "Head bandana"),
  [["#7a2f2a", "#e0d8c8", "#e0d8c8", "#8a8a80"], ["#2f3a4a", "#e0d8c8", "#e0d8c8", "#8a8a80"],
   ["#2b2b2e", "#e0d8c8", "#e0d8c8", "#8a8a80"], ["#5a5f4a", "#3a3c30", "#3a3c30", "#8a8a80"]], hair_clip=code(0.0))
a("balaclava", "head", "balaclava", N("Balaclava", "Balaclava"),
  [["#2b2b2e", "#1f1f1f", "#2b2b2e", "#8a8a80"], ["#5a5f4a", "#3a3c30", "#3a3c30", "#8a8a80"]],
  hair_clip=0.0, hide_beard=True)
a("helmet_tactical", "head", "helmet_tactical", N("Capacete tático", "Tactical helmet"),
  [["#4f553e", "#3a3e30", "#2b2b2e", "#6b6b66"], ["#2b2b2e", "#1f1f1f", "#3a3a3a", "#6b6b66"],
   ["#8a7a5a", "#6a5a40", "#2b2b2e", "#6b6b66"]], hair_clip=code(-0.015))
a("helmet_fire", "head", "helmet_fire", N("Capacete de bombeiro", "Firefighter helmet"),
  [["#8c3a3a", "#2b2b2e", "#d8c070", "#8a8a80"], ["#c9a43a", "#2b2b2e", "#2b2b2e", "#8a8a80"],
   ["#2b2b2e", "#1f1f1f", "#d8c070", "#8a8a80"]], hair_clip=code(0.0))
a("hard_hat", "head", "hard_hat", N("Capacete de obra", "Hard hat"),
  [["#d8b83a", "#a88a2a", "#2b2b2e", "#8a8a80"], ["#e6e2d8", "#b8b4aa", "#2b2b2e", "#8a8a80"],
   ["#d0702a", "#a05a20", "#2b2b2e", "#8a8a80"], ["#3a6ab8", "#2a5090", "#2b2b2e", "#8a8a80"]], hair_clip=code(0.01))

EYE = [["#2b2b2e", "#30404a80", "#8a8a80", "#b8b4aa"], ["#5b4636", "#30404a80", "#8a8a80", "#b8b4aa"],
       ["#b8b4aa", "#30404a80", "#8a8a80", "#d9d6cc"], ["#7a2f2a", "#30404a80", "#8a8a80", "#b8b4aa"]]
SUN = [["#2b2b2e", "#101418e6", "#8a8a80", "#b8b4aa"], ["#b8893a", "#2a2010e6", "#8a8a80", "#d9c070"],
       ["#d9d6cc", "#20303ae6", "#8a8a80", "#b8b4aa"]]
a("glasses", "eyes", "glasses", N("Óculos de grau", "Glasses"), EYE)
a("sunglasses", "eyes", "sunglasses", N("Óculos escuros", "Sunglasses"), SUN)
a("glasses_sport", "eyes", "glasses_sport", N("Óculos esportivos", "Sport glasses"), SUN)
a("glasses_tactical", "eyes", "glasses_tactical", N("Óculos táticos", "Tactical glasses"),
  [["#2b2b2e", "#3a3020c0", "#4f553e", "#6b6b66"], ["#4f553e", "#101418e6", "#2b2b2e", "#6b6b66"]])
a("goggles", "eyes", "goggles", N("Óculos de proteção", "Goggles"),
  [["#2b2b2e", "#a8c0c860", "#3a3a3a", "#8a8a80"], ["#c9a43a", "#a8c0c860", "#2b2b2e", "#8a8a80"]])

a("mask_bandana", "face", "mask_bandana", N("Bandana no rosto", "Face bandana"),
  [["#7a2f2a", "#e0d8c8", "#e0d8c8", "#8a8a80"], ["#2f3a4a", "#e0d8c8", "#e0d8c8", "#8a8a80"],
   ["#2b2b2e", "#e0d8c8", "#e0d8c8", "#8a8a80"], ["#5a5f4a", "#3a3c30", "#3a3c30", "#8a8a80"]], hide_beard=True)
a("mask_dust", "face", "mask_dust", N("Máscara contra poeira", "Dust mask"),
  [["#e6e2d8", "#b8b4aa", "#8a8a80", "#8a8a80"], ["#5a7a9a", "#d9d6cc", "#8a8a80", "#8a8a80"]], hide_beard=True)
a("respirator", "face", "respirator", N("Respirador", "Respirator"),
  [["#3a3a36", "#2b2b2e", "#c9a43a", "#6b6b66"], ["#5a5f4a", "#2b2b2e", "#3a3a3a", "#6b6b66"]], hide_beard=True)
a("face_shield", "face", "face_shield", N("Protetor facial", "Face shield"),
  [["#2b2b2e", "#c8dce060", "#2b2b2e", "#8a8a80"]])

a("earrings", "ears", "earrings", N("Brincos", "Earrings"),
  [["#d8b850", "#d8b850", "#d8b850", "#d8b850"], ["#c0c0c0", "#c0c0c0", "#c0c0c0", "#c0c0c0"]])
a("piercing", "ears", "piercing", N("Piercing", "Piercing"),
  [["#c0c0c0", "#c0c0c0", "#c0c0c0", "#c0c0c0"], ["#d8b850", "#d8b850", "#d8b850", "#d8b850"]])

SCARF = [["#7a2f2a", "#5a201c", "#e0d8c8", "#8a8a80"], ["#2f3a4a", "#1f2633", "#e0d8c8", "#8a8a80"],
         ["#8a8170", "#5a5446", "#2b2b2e", "#8a8a80"], ["#3e6b3a", "#2a4a28", "#e0d8c8", "#8a8a80"],
         ["#2b2b2e", "#1f1f1f", "#7a2f2a", "#8a8a80"]]
a("scarf_simple", "neck", "scarf_simple", N("Cachecol", "Scarf"), SCARF)
a("scarf_long", "neck", "scarf_long", N("Cachecol longo", "Long scarf"), SCARF)
a("bandana_neck", "neck", "bandana_neck", N("Bandana no pescoço", "Neck bandana"), SCARF)
a("shemagh", "neck", "shemagh", N("Shemagh", "Shemagh"),
  [["#c9b99a", "#2b2b2e", "#2b2b2e", "#8a8a80"], ["#d9d6cc", "#7a2f2a", "#7a2f2a", "#8a8a80"],
   ["#5a5f4a", "#2b2b2e", "#2b2b2e", "#8a8a80"]])
a("neck_gaiter", "neck", "neck_gaiter", N("Bandana tubular", "Neck gaiter"), SCARF)

a("chain", "necklace", "chain", N("Corrente", "Chain"),
  [["#d8b850", "#d8b850", "#d8b850", "#d8b850"], ["#c0c0c0", "#c0c0c0", "#c0c0c0", "#c0c0c0"]])
a("dog_tags", "necklace", "dog_tags", N("Plaquinhas militares", "Dog tags"),
  [["#b8b4aa", "#8a8a80", "#8a8a80", "#b8b4aa"]])

VEST = [["#4f553e", "#3a3e30", "#2b2b2e", "#6b6b66"], ["#2b2b2e", "#1f1f1f", "#3a3a3a", "#6b6b66"],
        ["#8a7a5a", "#6a5a40", "#2b2b2e", "#6b6b66"], ["#2f3a4a", "#1f2633", "#d9d6cc", "#6b6b66"]]
a("vest_light", "vest", "vest_light", N("Colete leve", "Light vest"), VEST)
a("vest_tactical", "vest", "vest_tactical", N("Colete tático", "Tactical vest"), VEST)
a("vest_ballistic", "vest", "vest_ballistic", N("Colete à prova de balas", "Ballistic vest"), VEST)
a("chest_rig", "vest", "chest_rig", N("Colete de carga", "Chest rig"), VEST)
a("vest_hivis", "vest", "vest_hivis", N("Colete refletivo", "Hi-vis vest"),
  [["#d8e03a", "#c0c0b8", "#2b2b2e", "#8a8a80"], ["#e07a2a", "#c0c0b8", "#2b2b2e", "#8a8a80"]])
a("bandolier", "vest", "bandolier", N("Bandoleira", "Bandolier"),
  [["#5b4636", "#c9a43a", "#3a2e24", "#c9a43a"], ["#2b2b2e", "#c9a43a", "#1f1f1f", "#c9a43a"]])
a("belt_tactical", "belt", "belt_tactical", N("Cinto tático", "Tactical belt"), VEST)

# decals (painted on the body: tattoos, patches, bands) -----------------------
decals = {
    "tattoo_arm": dict(slot="arm_upper", part=A, rect=[0, 8, 2, 14], skin=True, ink=True, name=N("Tatuagem no braço", "Arm tattoo"),
                       colors=["#2a3a4a", "#3a2a2a", "#2b2b2e"]),
    "tattoo_forearm": dict(slot="arm_lower", part=H, rect=[0, 8, 3, 13], skin=True, ink=True,
                           name=N("Tatuagem no antebraço", "Forearm tattoo"), colors=["#2a3a4a", "#3a2a2a", "#2b2b2e"]),
    "patch": dict(slot="arm_upper", part=A, rect=[3, 5, 2, 5], skin=False, name=N("Emblema no ombro", "Shoulder patch"),
                  colors=["#2b2b2e", "#7a2f2a", "#c9a43a", "#3e6b3a"]),
    "armband": dict(slot="arm_upper", part=A, rect=[0, 8, 8, 10], skin=False, name=N("Braçadeira", "Armband"),
                    colors=["#c02a2a", "#d9d6cc", "#2b2b2e", "#c9a43a"]),
    "wristband": dict(slot="arm_lower", part=H, rect=[0, 8, 13, 15], skin=False, name=N("Munhequeira", "Wristband"),
                      colors=["#2b2b2e", "#d9d6cc", "#7a2f2a", "#2f3a4a"]),
    "bracelet": dict(slot="arm_lower", part=H, rect=[0, 8, 14, 15], skin=False, name=N("Pulseira", "Bracelet"),
                     colors=["#d8b850", "#c0c0c0", "#5b4636"]),
}


# clothing shells (v0.7.2) ----------------------------------------------------
# Every garment that stands off the body draws a shell (char_shells.py); the
# shell parts it shows are listed in its cover like the body parts.
for _g in garments.values():          # feet run 0..0.32 m now: soles in the new v units
    if _g["slot"] == "feet":
        _g["cover"] = [[c[0], c[1], c[2], c[3], (0.6 if c[4] <= 1 else 1.0) if c[3] == SOLE else c[4]] + c[5:]
                       for c in _g["cover"]]


def shell(gid, sh, hood=False, tails=None, collar=True, pockets=False, over_legs=False):
    gm = garments[gid]
    gm["shell"] = sh
    outer = gm["slot"] == "torso_outer"
    extra = []
    if hood:
        extra.append(e(HOOD, 0, 15, outer=outer))
    if collar and gm["slot"] in ("torso", "torso_outer"):
        extra.append(e(COLLAR, 0, 15, outer=outer))
    if tails is not None:
        extra.append(e(TAILS, 0, tails, outer=outer))
    if pockets:
        extra.append(e(POCKETS, 0, 15, c1=1, c2=0))
    gm["cover"] = gm["cover"] + extra
    if over_legs:
        gm["over_legs"] = True


for _id in ("tshirt", "tshirt_print", "tshirt_stripe", "jersey", "polo", "longsleeve", "button_shirt", "flannel",
            "scrubs_top", "uniform_shirt", "camo_shirt"):
    shell(_id, "shirt")
for _id in ("tank_top", "crop_top"):
    shell(_id, "shirt", collar=False)
shell("hoodie", "sweatshirt", hood=True)
shell("sweater", "sweatshirt")
shell("hoodie_zip", "sweatshirt", hood=True)
for _id, _t in (("jacket", 2), ("denim_jacket", 2), ("varsity", 2), ("camo_jacket", 3), ("firefighter_coat", 6),
                ("lab_coat", 11), ("coat", 15), ("trench", 15)):
    shell(_id, "jacket", tails=_t)
shell("jacket_closed", "jacket", hood=True, tails=2)
shell("raincoat", "jacket", hood=True, tails=9)
shell("puffer", "puffer", hood=True, tails=3)
shell("puffer_vest", "puffer", tails=2)
for _id in ("jeans", "pants", "uniform_pants", "scrubs_pants", "bermuda", "shorts", "sport_shorts"):
    shell(_id, "pants", collar=False)
for _id in ("cargo", "camo_pants"):
    shell(_id, "loose", collar=False, pockets=True)
shell("sweatpants", "joggers", collar=False)
for _id in ("sneakers", "high_tops", "dress_shoes"):
    shell(_id, "sneaker", collar=False)
for _id in ("boots", "work_boots"):
    shell(_id, "boot", collar=False)
for _id in ("combat_boots", "rubber_boots"):
    shell(_id, "boot", collar=False, over_legs=True)

# colours from the user's basic-clothes sheet added to the generic pieces
garments["tshirt"]["variants"] += [["#3e5f8a", "#2f4a6e"], ["#6b4a8a", "#e0d8c8"], ["#4f553e", "#3a3e30"]]
garments["polo"]["variants"] += [["#232326", "#d9d6cc"]]
garments["flannel"]["variants"] += [["#b04a6a", "#3a1f2a"]]
garments["tank_top"]["variants"] += [["#8a8a88", "#6a6a68"]]
garments["crop_top"]["variants"] += [["#6a2a3a", "#4a1f2a"], ["#e6e2d8", "#c0bcb2"]]
garments["longsleeve"]["variants"] += [["#2a3452", "#1f2638"]]
garments["hoodie"]["variants"] += [["#8a8a88", "#6a6a68"], ["#2a3452", "#c03a3a"], ["#a83030", "#7a2020"]]
garments["sweater"]["variants"] += [["#2a3452", "#1f2638"]]
garments["jacket"]["variants"] += [["#1f1f22", NONE], ["#6b4a2e", NONE]]
garments["jacket_closed"]["variants"] += [["#1c1c1f", "#e6e2d8"]]
garments["coat"]["variants"] += [["#4f553e", "#3a3e30"]]
garments["pants"]["variants"] += [["#b8a27a", NONE]]
garments["cargo"]["variants"] += [["#4f553e", "#3e4230"]]
garments["bermuda"]["variants"] += [["#9a8a62", NONE], ["#8a8a88", NONE]]
garments["sneakers"]["variants"] += [["#232326", "#e6e2d8"], ["#c03a3a", "#e6e2d8"], ["#2f4aa0", "#e6e2d8"]]
garments["boots"]["variants"] += [["#7a5232", "#3a2a1c"]]

# pieces of the basic-clothes sheet that had no generic match -----------------
g("skull_tee", "torso", N("Camiseta caveira", "Skull tee"), "tshirt", [e(T, 0, 15), e(A, 0, 6)],
  [["#2b2b2e", "#1f1f22"]], print="skull")
shell("skull_tee", "shirt")
g("tactical_tee", "torso", N("Camiseta tática", "Tactical tee"), "tshirt",
  [e(T, 0, 15, PLACKET, 15), e(A, 0, 7, CUFF, 6)], [["#4f553e", "#3a3e30"], ["#2b2b2e", "#1f1f22"]])
shell("tactical_tee", "shirt")
g("varsity_hoodie", "torso", N("Moletom universitário", "College hoodie"), "hoodie",
  [e(T, 0, 15, KANGAROO), e(A, 0, 15), e(H, 0, 15, CUFF, 14)], [["#2a3452", "#1f2638"]], print="varsity_u")
shell("varsity_hoodie", "sweatshirt", hood=True)
g("sport_hoodie", "torso", N("Moletom esportivo", "Sport hoodie"), "hoodie",
  [e(T, 0, 15, KANGAROO), e(A, 0, 15), e(H, 0, 15, CUFF, 14)], [["#a83030", "#7a2020"], ["#8a8a88", "#6a6a68"]])
shell("sport_hoodie", "sweatshirt", hood=True)
g("windbreaker_stripe", "torso_outer", N("Corta-vento listrado", "Striped windbreaker"), "windbreaker",
  [e(T, 0, 15, PLACKET, 15, outer=True), e(A, 0, 15, SIDE, 2, outer=True), e(H, 0, 15, SIDE, 2, outer=True)],
  [["#1c1c1f", "#e6e2d8"]])
shell("windbreaker_stripe", "jacket", tails=2)
g("tactical_jacket", "torso_outer", N("Jaqueta tática", "Tactical jacket"), "windbreaker",
  [e(T, 0, 15, PLACKET, 15, outer=True), e(A, 0, 15, POCKET, 6, outer=True), e(H, 0, 15, CUFF, 14, outer=True)],
  [["#9a8462", "#7a6648"], ["#4f553e", "#3a3e30"]])
shell("tactical_jacket", "jacket", tails=3)
g("parka", "torso_outer", N("Parka", "Parka"), "winter_coat",
  [e(T, 0, 15, PLACKET, 15, outer=True), e(A, 0, 15, outer=True), e(H, 0, 15, CUFF, 14, outer=True)],
  [["#4f553e", "#3a3e30"], ["#2b2b2e", "#1f1f22"]])
shell("parka", "jacket", hood=True, tails=8)
g("scrubs_set_top", "torso", N("Pijama cirúrgico", "Scrubs"), "scrubs_top",
  [e(T, 0, 15, PLACKET, 6), e(A, 0, 6)], [["#5a7ac0", "#4a68a8"], ["#4a8a8a", "#3a7070"]])
shell("scrubs_set_top", "shirt")
g("tactical_pants", "legs", N("Calça tática", "Tactical pants"), "cargo_pants",
  [e(S, 0, 15), e(F, 0, 15, POCKET, 6), e(SH, 0, 15)], [["#232326", "#18181a"]])
shell("tactical_pants", "loose", collar=False, pockets=True)
g("short_shorts", "legs", N("Short curto", "Short shorts"), "shorts", [e(S, 0, 15), e(F, 0, 4)],
  [["#5a7aa0", NONE], ["#2b2b2e", NONE]])
shell("short_shorts", "pants", collar=False)
g("cargo_bermuda", "legs", N("Bermuda cargo", "Cargo shorts"), "shorts",
  [e(S, 0, 15), e(F, 0, 15, POCKET, 6), e(SH, 0, 2)], [["#9a8a62", "#7a6a48"], ["#232326", "#18181a"]])
shell("cargo_bermuda", "loose", collar=False, pockets=True)
g("running_shoes", "feet", N("Tênis de corrida", "Running shoes"), "sneakers", [e(FT, 0, 15, SOLE, 0.6)],
  [["#c03a3a", "#e6e2d8"], ["#2f4aa0", "#e6e2d8"]])
shell("running_shoes", "sneaker", collar=False)
g("tall_boots", "feet", N("Coturno alto", "Tall combat boots"), "combat_boots",
  [e(FT, 0, 15, SOLE, 1.0), e(SH, 6, 15, outer=True)], [["#1f1f22", "#121214"]])
shell("tall_boots", "boot", collar=False, over_legs=True)

# streetwear sheet (brand pieces: same cut and colours, the chest mark and the
# name changed a little) -------------------------------------------------------
HOODIE = lambda: [e(T, 0, 15, KANGAROO), e(A, 0, 15), e(H, 0, 15, CUFF, 14)]
TEE = lambda: [e(T, 0, 15), e(A, 0, 6)]


def street(gid, slot, pt, en, item, cover, variants, sh, prnt=None, **kw):
    sh_kw = {k: kw.pop(k) for k in ("hood", "tails", "collar", "pockets", "over_legs") if k in kw}
    g(gid, slot, N(pt, en), item, cover, variants, **({"print": prnt} if prnt else {}), **kw)
    shell(gid, sh, **sh_kw)


# sets (hoodie part; the trousers are separate pieces below)
street("niko_tech_hoodie", "torso", "Moletom Niko Tech", "Niko Tech hoodie", "hoodie", HOODIE(),
       [["#1f1f22", "#151517"], ["#23497a", "#1a3a63"]], "sweatshirt", "niko_tech", hood=True)
street("niko_tech_hoodie_grey", "torso", "Moletom Niko Tech cinza", "Niko Tech hoodie (grey)", "hoodie", HOODIE(),
       [["#a6a6a2", "#8a8a86"]], "sweatshirt", "niko_tech_dark", hood=True)
street("sina_hoodie", "torso", "Moletom Sina World", "Sina World hoodie", "hoodie", HOODIE(),
       [["#4b2a7a", "#3a1f60"], ["#3f6fb0", "#305a94"]], "sweatshirt", "sina_world", hood=True)
street("sina_hoodie_black", "torso", "Moletom Sina World preto", "Sina World hoodie (black)", "hoodie", HOODIE(),
       [["#1c1c1f", "#141416"]], "sweatshirt", "sina_world_cream", hood=True)
street("sina_hoodie_grey", "torso", "Moletom Sina World cinza", "Sina World hoodie (grey)", "hoodie", HOODIE(),
       [["#a8a8a4", "#8a8a86"]], "sweatshirt", "sina_world_gold", hood=True)
street("cortez_hoodie", "torso", "Moletom Cortez", "Cortez hoodie", "hoodie", HOODIE(),
       [["#25271c", "#1c1e15"], ["#1e2a1e", "#162016"]], "sweatshirt", "cortez_oval", hood=True)
street("essencials_hoodie", "torso", "Moletom Essencials", "Essencials hoodie", "hoodie", HOODIE(),
       [["#d8c9a8", "#c0b090"]], "sweatshirt", "essencials", hood=True)
street("niko_hoodie", "torso", "Moletom Niko", "Niko hoodie", "hoodie", HOODIE(),
       [["#1c1c1f", "#141416"]], "sweatshirt", "niko_tech", hood=True)
street("adibas_hoodie", "torso", "Moletom Adibas", "Adibas hoodie", "hoodie",
       [e(T, 0, 15, KANGAROO), e(A, 0, 15, SIDE, 2, c2=2), e(H, 0, 15, SIDE, 2, c2=2)],
       [["#1c1c1f", "#141416", "#e6e2d8"]], "sweatshirt", "adibas_small", hood=True)
street("jordao_hoodie", "torso", "Moletom Jordão", "Jordão hoodie", "hoodie", HOODIE(),
       [["#1c1c1f", "#141416"]], "sweatshirt", "jordao", hood=True)
street("lacosta_hoodie", "torso", "Moletom Lacosta", "Lacosta hoodie", "hoodie", HOODIE(),
       [["#2e5a32", "#234a27"]], "sweatshirt", "lacosta_big", hood=True)
# tees and tanks
street("niko_tee", "torso", "Camiseta Niko Dry", "Niko Dry tee", "tshirt", TEE(),
       [["#1c1c1f", "#141416"]], "shirt", "niko_tick")
street("lacosta_polo", "torso", "Polo Lacosta", "Lacosta polo", "tshirt",
       [e(T, 0, 15, PLACKET, 15), e(A, 0, 6, CUFF, 6)], [["#2f4a22", "#24391a"]], "shirt", "lacosta_small")
street("adibas_tee", "torso", "Camiseta Adibas", "Adibas tee", "tshirt",
       [e(T, 0, 15), e(A, 0, 6, SIDE, 2, c2=2)], [["#1c2433", "#141a26", "#e6e2d8"]], "shirt", "adibas")
street("jordao_tee", "torso", "Camiseta Jordão", "Jordão tee", "tshirt", TEE(),
       [["#1c1c1f", "#141416"]], "shirt", "jordao")
street("cortez_tee", "torso", "Camiseta Cortez", "Cortez tee", "tshirt",
       [e(T, 0, 15), e(A, 0, 6, CAMO)], [["#1c1c1f", "#3a3e2a"]], "shirt", "cortez_oval")
street("sina_tee", "torso", "Camiseta Sina World", "Sina World tee", "tshirt", TEE(),
       [["#5a2e8a", "#4a2472"]], "shirt", "sina_world")
street("oakly_tee", "torso", "Camiseta Oakly", "Oakly tee", "tshirt", TEE(),
       [["#1e2230", "#161a24"]], "shirt", "oakly")
street("niko_tank", "torso", "Regata Niko", "Niko tank top", "tshirt", [e(T, 0, 15)],
       [["#1c1c1f", "#141416"]], "shirt", "niko_tick_small", collar=False)
# jackets and windbreakers (outer layer)
OUT = lambda pat=SOLID, w=0: [e(T, 0, 15, pat, w, outer=True), e(A, 0, 15, outer=True), e(H, 0, 15, CUFF, 14, outer=True)]
street("niko_windrunner", "torso_outer", "Corta-vento Niko", "Niko windrunner", "windbreaker",
       [e(T, 0, 15, YOKE, 9, outer=True, c1=1, c2=0), e(A, 0, 15, outer=True), e(H, 0, 15, outer=True)],
       [["#e6e6e2", "#3a3e2e"]], "jacket", "niko_tick_small", hood=True, tails=2)
street("niko_tech_jacket", "torso_outer", "Jaqueta Niko Tech", "Niko Tech jacket", "windbreaker",
       [e(T, 0, 15, BLOCK, 9, outer=True, c1=1, c2=0), e(A, 0, 15, outer=True), e(H, 0, 15, BLOCK, 8, outer=True, c1=1, c2=0)],
       [["#6a9a88", "#1c1c1f"]], "jacket", "niko_tick_small", hood=True, tails=2)
street("north_jacket", "torso_outer", "Jaqueta North Peak", "North Peak jacket", "windbreaker", OUT(PLACKET, 15),
       [["#1c1c1f", "#3a3a3c"]], "jacket", "north_peak", hood=True, tails=2)
street("stone_jacket", "torso_outer", "Jaqueta Stone Isle", "Stone Isle jacket", "windbreaker", OUT(PLACKET, 15),
       [["#2a3324", "#1f261b", "#d8b83a"]], "jacket", None, hood=True, tails=3,
       prints=[[A, [2, 5, 2, 6], 2]])
street("montcler_puffer", "torso_outer", "Puffer Montcler", "Montcler puffer", "winter_coat", OUT(STRIPES, 2),
       [["#dcdcd8", "#c4c4c0"]], "puffer", "montcler", hood=True, tails=3)
street("trapstr_puffer", "torso_outer", "Puffer Trapstr", "Trapstr puffer", "winter_coat", OUT(STRIPES, 2),
       [["#1c1c1f", "#141416", "#d8b83a"], ["#1f2b22", "#17211a", "#d8b83a"]], "puffer", "trapstr", hood=True, tails=3,
       prints=[[A, [2, 5, 2, 6], 2]])
street("north_puffer", "torso_outer", "Puffer North Peak", "North Peak puffer", "winter_coat", OUT(STRIPES, 2),
       [["#1f2b22", "#17211a"]], "puffer", "north_peak", hood=True, tails=3)
street("cortez_shell", "torso_outer", "Jaqueta Cortez", "Cortez shell jacket", "windbreaker", OUT(PLACKET, 15),
       [["#26301f", "#1d2518"]], "jacket", "cortez_text", hood=True, tails=2)
street("arctex_shell", "torso_outer", "Jaqueta Arc'tex", "Arc'tex shell jacket", "windbreaker", OUT(PLACKET, 15),
       [["#1e2024", "#16181b"]], "jacket", "arctex", hood=True, tails=2)
# trousers
street("niko_tech_pant", "legs", "Calça Niko Tech", "Niko Tech pants", "sweatpants",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15, CUFF, 1)],
       [["#1f1f22", "#151517"], ["#a6a6a2", "#8a8a86"], ["#23497a", "#1a3a63"]], "joggers", "niko_leg")
street("cortez_cargo", "legs", "Cargo Cortez", "Cortez cargo pants", "cargo_pants",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15)], [["#4a4f30", "#3a3e25"]], "loose", "cortez_leg", pockets=True)
street("trapstr_cargo", "legs", "Cargo Trapstr", "Trapstr cargo pants", "cargo_pants",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15)], [["#1c1c1f", "#141416"]], "loose", None, pockets=True)
street("stone_cargo", "legs", "Cargo Stone Isle", "Stone Isle cargo pants", "cargo_pants",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15)], [["#2a3324", "#1f261b"]], "loose", None, pockets=True)
street("carhard_cargo", "legs", "Cargo Carhard", "Carhard cargo pants", "cargo_pants",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15)], [["#9a7a4a", "#7a5f38"]], "loose", None, pockets=True)
street("adibas_trackpant", "legs", "Calça Adibas", "Adibas track pants", "sweatpants",
       [e(S, 0, 15), e(F, 0, 15, SIDE, 2), e(SH, 0, 15, SIDE, 2)], [["#1c1c1f", "#e6e2d8"]], "pants")
street("niko_jogger", "legs", "Jogger Niko", "Niko joggers", "sweatpants",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15, CUFF, 1)], [["#1c1c1f", "#141416"]], "joggers", "niko_leg")
street("comfort_sweatpants", "legs", "Moletom conforto", "Comfort sweatpants", "sweatpants",
       [e(S, 0, 15), e(F, 0, 15), e(SH, 0, 15, CUFF, 1)], [["#8a8a88", "#6a6a68"]], "joggers")
# shorts
SHORT = lambda pat=SOLID, w=0: [e(S, 0, 15), e(F, 0, 9, pat, w)]
street("niko_short", "legs", "Short Niko Tech", "Niko Tech shorts", "shorts", SHORT(),
       [["#1c1c1f", "#141416"]], "pants", "niko_leg")
street("cortez_short", "legs", "Short Cortez", "Cortez shorts", "shorts", SHORT(),
       [["#1c2433", "#141a26"]], "pants", None)
street("sina_short", "legs", "Short Sina World", "Sina World shorts", "shorts", SHORT(),
       [["#4b2a7a", "#3a1f60"]], "pants", "sina_leg")
street("adibas_short", "legs", "Short Adibas", "Adibas shorts", "shorts", SHORT(SIDE, 2),
       [["#1c1c1f", "#e6e2d8"]], "pants")
street("lacosta_short", "legs", "Short Lacosta", "Lacosta shorts", "shorts", SHORT(),
       [["#a6a6a2", "#8a8a86"]], "pants")
street("oakly_short", "legs", "Short Oakly", "Oakly shorts", "shorts", SHORT(),
       [["#1c1c1f", "#141416"]], "pants")
street("jordao_short", "legs", "Short Jordão", "Jordão shorts", "shorts", SHORT(),
       [["#1c1c1f", "#141416"]], "pants", "jordao_leg")
# shoes (colours: upper, sole/detail)
SNK = lambda: [e(FT, 0, 15, SOLE, 0.6)]
street("af_one", "feet", "Tênis Air Fort", "Air Fort sneakers", "sneakers", SNK(), [["#ecebe6", "#d8d6cf"]], "sneaker",
       collar=False)
street("air_maxi", "feet", "Tênis Air Maxi", "Air Maxi sneakers", "sneakers", SNK(), [["#2b2b2e", "#ecebe6"]], "sneaker",
       collar=False)
street("dunko", "feet", "Tênis Dunko", "Dunko sneakers", "sneakers", SNK(), [["#9a9a96", "#ecebe6"]], "sneaker",
       collar=False)
street("jordao_one", "feet", "Tênis Jordão 1", "Jordão 1 sneakers", "sneakers",
       [e(FT, 0, 15, SOLE, 0.6), e(SH, 13, 15, outer=True)], [["#b02a2e", "#ecebe6"]], "sneaker", collar=False)
street("sambo", "feet", "Tênis Sambo", "Sambo sneakers", "sneakers", SNK(), [["#ecebe6", "#2b2b2e"]], "sneaker",
       collar=False)
street("ultra_boots", "feet", "Tênis Ultra", "Ultra sneakers", "sneakers", SNK(), [["#1c1c1f", "#ecebe6"]], "sneaker",
       collar=False)
street("balanco_574", "feet", "Tênis Balanço 574", "Balanço 574 sneakers", "sneakers", SNK(), [["#b8a888", "#ecebe6"]],
       "sneaker", collar=False)
street("tn_plus", "feet", "Tênis TN Plus", "TN Plus sneakers", "sneakers", SNK(), [["#6a3a9a", "#ecebe6"]], "sneaker",
       collar=False)
street("oakly_flak", "feet", "Tênis Oakly Flak", "Oakly Flak shoes", "sneakers", SNK(), [["#1c1c1f", "#3a3a3c"]],
       "sneaker", collar=False)
street("timber_boots", "feet", "Bota Timberlândia", "Timberlândia boots", "hiking_boots",
       [e(FT, 0, 15, SOLE, 1.0)], [["#c8902e", "#5a3a1c"]], "boot", collar=False)

# accessories from the sheets
acc["cap"]["colors"] = acc["cap"]["colors"] + [["#1c1c1f", "#1c1c1f", "#e6e2d8", "#8a8a80"],
                                               ["#3a3e2a", "#2a2e1f", "#d8b83a", "#8a8a80"],
                                               ["#b02a2e", "#ecebe6", "#ecebe6", "#8a8a80"],
                                               ["#d0702a", "#d0702a", "#2b2b2e", "#8a8a80"]]
acc["vest_police"] = dict(slot="vest", overlay="vest_ballistic", name=N("Colete policial", "Police vest"),
                          colors=[["#1f2633", "#161c26", "#d9d6cc", "#6b6b66"]], print="police_vest")
acc["vest_hunter"] = dict(slot="vest", overlay="vest_light", name=N("Colete de caça", "Hunting vest"),
                          colors=[["#d0602a", "#b04a20", "#2b2b2e", "#8a8a80"]])

# found items -> look --------------------------------------------------------
items = {
    "tshirt": {"g": "tshirt"}, "longsleeve_shirt": {"g": "longsleeve"}, "flannel_shirt": {"g": "flannel"},
    "hoodie": {"g": "hoodie"}, "wool_sweater": {"g": "sweater"}, "scrubs_top": {"g": "scrubs_top"},
    "police_shirt": {"g": "uniform_shirt"}, "leather_jacket": {"g": "jacket"}, "denim_jacket": {"g": "denim_jacket"},
    "windbreaker": {"g": "jacket_closed"}, "winter_coat": {"g": "coat"}, "raincoat": {"g": "raincoat"},
    "firefighter_jacket": {"g": "firefighter_coat"}, "jeans": {"g": "jeans"}, "cargo_pants": {"g": "cargo"},
    "sweatpants": {"g": "sweatpants"}, "shorts": {"g": "shorts"}, "scrubs_pants": {"g": "scrubs_pants"},
    "police_pants": {"g": "uniform_pants"}, "sneakers": {"g": "sneakers"}, "hiking_boots": {"g": "boots"},
    "work_boots": {"g": "work_boots"}, "rubber_boots": {"g": "rubber_boots"}, "flip_flops": {"g": "flip_flops"},
    "combat_boots": {"g": "combat_boots"}, "work_gloves": {"g": "work_gloves"}, "leather_gloves": {"g": "gloves"},
    "wool_gloves": {"g": "gloves"},
    "baseball_cap": {"a": "cap"}, "beanie": {"a": "beanie"}, "riot_helmet": {"a": "helmet_tactical", "v": 1},
    "hard_hat": {"a": "hard_hat"}, "firefighter_helmet": {"a": "helmet_fire"},
    "motorcycle_helmet": {"a": "helmet_tactical", "v": 1}, "military_helmet": {"a": "helmet_tactical"},
    "gas_mask": {"a": "respirator"}, "police_vest": {"a": "vest_ballistic", "v": 3},
    "scrap_armor_vest": {"a": "vest_ballistic", "v": 2}, "military_vest": {"a": "vest_tactical"},
}

# Accessories that can be found as items (clothing stores, wardrobes): item ->
# the accessories one of them can be. The first is the item's default look.
ACC_ITEMS = {
    "baseball_cap": ["cap", "cap_flat", "cap_trucker"],
    "beanie": ["beanie"],
    "sun_hat": ["hat_bucket", "hat_wide", "hat_straw"],
    "head_bandana": ["bandana_head"],
    "loose_hood": ["hood_up"],
    "balaclava": ["balaclava"],
    "eyewear": ["sunglasses", "glasses", "glasses_sport", "glasses_tactical", "goggles"],
    "face_mask": ["mask_bandana", "mask_dust", "face_shield"],
    "earrings": ["earrings", "piercing"],
    "scarf": ["scarf_simple", "scarf_long", "bandana_neck", "shemagh", "neck_gaiter"],
    "necklace": ["chain", "dog_tags"],
    "light_vest": ["vest_light", "chest_rig", "vest_hivis", "vest_police", "vest_hunter"],
    "belt_gear": ["belt_tactical", "bandolier"],
}
for _iid, _looks in ACC_ITEMS.items():
    items.setdefault(_iid, {"a": _looks[0]})
    for _a in _looks:
        assert _a in acc, _a
        acc[_a].setdefault("item", _iid)
# finds: item -> every look (garment or accessory id) a found one may have.
finds = {}
for _gid, _g in garments.items():
    finds.setdefault(_g["item"], []).append(_gid)
for _iid, _looks in ACC_ITEMS.items():
    finds.setdefault(_iid, []).extend(_looks)


# looks ------------------------------------------------------------------------
def W(**slots):
    out = {}
    for k, v in slots.items():
        if v is None:
            continue
        gid, var = (v if isinstance(v, tuple) else (v, 0))
        out[k] = {"g": gid, "v": var}
    return out


def both(**slots):
    return dict(m=W(**slots), f=W(**slots))


# the 16 combinations of the user's basic-clothes sheet, then the 8 sets of
# the streetwear sheet
presets = [
    dict(id="survivor", name=N("Sobrevivente civil", "Civilian survivor"),
         **both(torso=("tshirt", 12), legs=("jeans", 1), feet=("sneakers", 6))),
    dict(id="lumberjack", name=N("Lenhador", "Lumberjack"),
         **both(torso=("flannel", 0), legs=("jeans", 1), feet=("boots", 5))),
    dict(id="tactical", name=N("Tático", "Tactical"),
         **both(torso=("tactical_tee", 0), legs=("cargo", 4), feet="combat_boots", vest=("vest_tactical", 1),
                hands=("fingerless", 1))),
    dict(id="police", name=N("Policial", "Police"),
         **both(torso=("uniform_shirt", 0), legs=("uniform_pants", 0), feet="combat_boots", vest="vest_police",
                belt=("belt_tactical", 1))),
    dict(id="firefighter", name=N("Bombeiro", "Firefighter"),
         **both(torso=("tshirt", 1), torso_outer=("firefighter_coat", 1), legs=("cargo", 2), feet="rubber_boots",
                hands="work_gloves")),
    dict(id="medic", name=N("Médico", "Medic"),
         **both(torso=("scrubs_set_top", 0), torso_outer="lab_coat", legs=("pants", 0), feet=("sneakers", 6),
                arm_upper="armband")),
    dict(id="explorer", name=N("Explorador", "Explorer"),
         **both(torso=("tshirt", 6), torso_outer=("jacket", 9), legs=("pants", 1), feet=("boots", 5),
                head=("hat_wide", 0))),
    dict(id="biker", name=N("Motociclista", "Biker"),
         m=W(torso=("tshirt", 1), torso_outer=("jacket", 8), legs=("jeans", 1), feet="combat_boots", hands="fingerless"),
         f=W(torso=("tank_top", 1), torso_outer=("jacket", 8), legs=("jeans", 1), feet="combat_boots",
             hands="fingerless")),
    dict(id="sporty", name=N("Esportista", "Sporty"),
         **both(torso=("sport_hoodie", 0), legs=("sweatpants", 1), feet=("sneakers", 6))),
    dict(id="college", name=N("Universitário", "College"),
         **both(torso="varsity_hoodie", legs=("pants", 5), feet=("sneakers", 0))),
    dict(id="military", name=N("Militar", "Military"),
         **both(torso=("camo_shirt", 0), legs=("camo_pants", 0), feet="combat_boots", hands=("fingerless", 4))),
    dict(id="urban_f", name=N("Feminina urbana", "Urban (women)"),
         m=W(torso=("longsleeve", 4), legs=("jeans", 1), feet=("sneakers", 6)),
         f=W(torso=("crop_top", 12), legs=("jeans", 1), feet=("sneakers", 6))),
    dict(id="tactical_f", name=N("Feminina tática", "Tactical (women)"),
         **both(torso=("tank_top", 1), legs="tactical_pants", feet="combat_boots", vest=("chest_rig", 1),
                hands=("fingerless", 1))),
    dict(id="nurse", name=N("Enfermeira", "Nurse"),
         **both(torso=("scrubs_set_top", 0), legs=("scrubs_pants", 1), feet=("sneakers", 0))),
    dict(id="athlete", name=N("Atleta", "Athlete"),
         m=W(torso=("tank_top", 1), legs=("sport_shorts", 0), feet=("running_shoes", 0)),
         f=W(torso=("tank_top", 1), legs=("leggings", 0), feet=("running_shoes", 1))),
    dict(id="hunter", name=N("Caçador", "Hunter"),
         **both(torso=("longsleeve", 3), legs=("cargo", 4), feet=("boots", 5), vest="vest_hunter",
                head=("cap", 9))),
    # streetwear sets
    dict(id="set_tech_black", name=N("Conjunto Niko Tech preto", "Niko Tech set (black)"),
         **both(torso=("niko_tech_hoodie", 0), legs=("niko_tech_pant", 0), feet="af_one")),
    dict(id="set_tech_grey", name=N("Conjunto Niko Tech cinza", "Niko Tech set (grey)"),
         **both(torso="niko_tech_hoodie_grey", legs=("niko_tech_pant", 1), feet="dunko")),
    dict(id="set_tech_blue", name=N("Conjunto Niko Tech azul", "Niko Tech set (blue)"),
         **both(torso=("niko_tech_hoodie", 1), legs=("niko_tech_pant", 2), feet="air_maxi")),
    dict(id="set_sina_black", name=N("Conjunto Sina World preto", "Sina World set (black)"),
         **both(torso="sina_hoodie_black", legs="niko_jogger", feet="air_maxi")),
    dict(id="set_sina_grey", name=N("Conjunto Sina World cinza", "Sina World set (grey)"),
         **both(torso="sina_hoodie_grey", legs="comfort_sweatpants", feet="sambo")),
    dict(id="set_trapstr", name=N("Puffer Trapstr", "Trapstr puffer"),
         **both(torso=("tshirt", 1), torso_outer=("trapstr_puffer", 1), legs="trapstr_cargo", feet="ultra_boots")),
    dict(id="set_cortez", name=N("Moletom Cortez", "Cortez hoodie"),
         **both(torso=("cortez_hoodie", 0), legs="cortez_cargo", feet="timber_boots")),
    dict(id="set_north", name=N("Puffer North Peak", "North Peak puffer"),
         **both(torso=("tshirt", 1), torso_outer="north_puffer", legs="stone_cargo", feet="timber_boots")),
]

# the ten classes of the user's class sheet, one look per sex
professions = {
    "doctor": dict(m=W(torso=("scrubs_set_top", 0), torso_outer="lab_coat", legs=("pants", 0), feet=("sneakers", 0)),
                   f=W(torso=("scrubs_set_top", 0), torso_outer="lab_coat", legs=("pants", 0), feet=("sneakers", 0))),
    "police": dict(m=W(torso=("uniform_shirt", 0), legs=("uniform_pants", 0), feet="combat_boots", head=("cap", 1),
                       vest="vest_police", belt=("belt_tactical", 1)),
                   f=W(torso=("uniform_shirt", 0), legs=("uniform_pants", 0), feet="combat_boots",
                       vest="vest_police", belt=("belt_tactical", 1))),
    "firefighter": dict(m=W(torso=("tshirt", 1), torso_outer=("firefighter_coat", 1), legs=("cargo", 2),
                            feet="rubber_boots", hands="work_gloves", head="helmet_fire"),
                        f=W(torso=("tshirt", 1), torso_outer=("firefighter_coat", 1), legs=("cargo", 2),
                            feet="rubber_boots", hands="work_gloves", head="helmet_fire")),
    "mechanic": dict(m=W(torso=("tshirt", 6), legs=("cargo", 2), feet="work_boots", hands=("gloves", 1), head=("cap", 0)),
                     f=W(torso=("tank_top", 2), legs=("cargo", 2), feet="work_boots", hands=("gloves", 1),
                         head=("bandana_head", 0))),
    "carpenter": dict(m=W(torso=("flannel", 3), legs=("jeans", 0), feet="work_boots", hands="work_gloves",
                          belt="belt_tactical"),
                      f=W(torso=("flannel", 0), legs=("jeans", 1), feet="work_boots", hands="work_gloves")),
    "farmer": dict(m=W(torso=("flannel", 2), legs=("jeans", 0), feet="rubber_boots", head="hat_straw"),
                   f=W(torso=("longsleeve", 7), legs=("jeans", 0), feet="rubber_boots", head="hat_straw")),
    "cook": dict(m=W(torso=("tshirt", 0), legs=("pants", 0), feet=("dress_shoes", 2), head=("bandana_head", 2)),
                 f=W(torso=("tshirt", 0), legs=("pants", 0), feet=("dress_shoes", 2), head=("bandana_head", 0))),
    "electrician": dict(m=W(torso=("uniform_shirt", 2), legs=("cargo", 0), feet="work_boots", hands="work_gloves",
                            head=("hard_hat", 3), vest=("vest_hivis", 1)),
                        f=W(torso=("uniform_shirt", 2), legs=("cargo", 0), feet="work_boots", hands="work_gloves",
                            head=("hard_hat", 3))),
    "teacher": dict(m=W(torso=("button_shirt", 3), legs=("pants", 4), feet=("dress_shoes", 1), eyes="glasses"),
                    f=W(torso=("sweater", 8), legs=("pants", 1), feet=("dress_shoes", 1), eyes=("glasses", 1))),
    "unemployed": dict(m=W(torso=("tshirt", 2), legs=("jeans", 0), feet=("sneakers", 4)),
                       f=W(torso=("tshirt", 5), legs=("jeans", 0), feet=("sneakers", 0))),
}

HAIR = [("short", "Curto", "Short"), ("long", "Longo", "Long"), ("curly", "Cacheado", "Curly"),
        ("buzz", "Raspado", "Buzz cut"), ("buzz_low", "Raspado rente", "Low buzz"),
        ("fade_low", "Degradê baixo", "Low fade"), ("fade_mid", "Degradê médio", "Mid fade"),
        ("fade_high", "Degradê alto", "High fade"), ("crew", "Militar", "Crew cut"), ("social", "Social", "Classic"),
        ("side_part", "Repartido de lado", "Side part"), ("textured", "Texturizado", "Textured"),
        ("wavy", "Ondulado", "Wavy"), ("curtains", "Cortininha", "Curtains"), ("flow", "Solto médio", "Flow"),
        ("messy", "Bagunçado", "Messy"), ("kinky_short", "Crespo curto", "Short coily"),
        ("kinky_medium", "Crespo médio", "Medium coily"), ("high_top", "High top", "High top"),
        ("curly_medium", "Cacheado médio", "Medium curls"), ("curly_big", "Cacheado volumoso", "Big curls"),
        ("afro", "Black power", "Afro"), ("spiky", "Espetado", "Spiky"), ("dreads_short", "Dreads curtos", "Short locs"),
        ("dreads_long", "Dreads longos", "Long locs"), ("mohawk", "Moicano", "Mohawk"),
        ("mohawk_tall", "Moicano alto", "Tall mohawk"), ("faux_hawk", "Moicano disfarçado", "Faux hawk"),
        ("undercut", "Undercut", "Undercut"), ("lined", "Com risca", "Hard part"),
        ("freestyle", "Desenho na lateral", "Freestyle"), ("cornrows", "Trança nagô", "Cornrows"),
        ("pixie", "Joãozinho", "Pixie"), ("bob", "Chanel", "Bob"), ("long_wavy", "Longo ondulado", "Long wavy"),
        ("long_curly", "Longo cacheado", "Long curly"), ("bun", "Coque", "Bun"),
        ("ponytail", "Rabo de cavalo", "Ponytail"), ("bald", "Careca", "Bald")]
BEARD = [("none", "Sem barba", "None"), ("stubble", "Por fazer", "Stubble"), ("short", "Curta", "Short"),
         ("sparse", "Rala", "Sparse"), ("medium", "Média", "Medium"), ("full", "Cheia", "Full"),
         ("long", "Longa", "Long"), ("viking", "Viking", "Viking"), ("boxed", "Quadrada", "Boxed"),
         ("angular", "Angular", "Angular"), ("messy", "Desgrenhada", "Messy"), ("fade", "Degradê", "Faded"),
         ("goatee", "Cavanhaque", "Goatee"), ("circle", "Círculo", "Circle"), ("van_dyke", "Van Dyke", "Van Dyke"),
         ("outline", "Contorno", "Chin strap"), ("mustache", "Bigode", "Mustache"),
         ("mustache_thick", "Bigodão", "Thick mustache"), ("handlebar", "Bigode guidão", "Handlebar")]

# Footwear: only the plain sneakers, the high-tops and the work boots stay
# (the player's choice, 2026-12-11). Every other shoe becomes the closest of
# the three and gives it its colourways; old saves are converted through
# "replaced".
KEEP_FEET = ("sneakers", "high_tops", "work_boots")
FEET_REPLACE = {
    "dress_shoes": "sneakers", "running_shoes": "sneakers", "af_one": "sneakers", "air_maxi": "sneakers",
    "dunko": "sneakers", "sambo": "sneakers", "ultra_boots": "sneakers", "balanco_574": "sneakers",
    "tn_plus": "sneakers", "oakly_flak": "sneakers", "flip_flops": "sneakers", "jordao_one": "high_tops",
    "boots": "work_boots", "combat_boots": "work_boots", "rubber_boots": "work_boots",
    "tall_boots": "work_boots", "timber_boots": "work_boots",
}
assert set(FEET_REPLACE) | set(KEEP_FEET) == {k for k, v in garments.items() if v["slot"] == "feet"}
_OLD_VARIANTS = {k: [list(v) for v in garments[k]["variants"]] for k in FEET_REPLACE}
for _old, _new in FEET_REPLACE.items():
    for _v in garments[_old]["variants"]:
        if "none" not in _v and _v not in garments[_new]["variants"]:
            garments[_new]["variants"].append(list(_v))


def _remap(gid, var):
    """(garment, colour index) after the footwear cut."""
    if gid not in FEET_REPLACE:
        return gid, var
    old = _OLD_VARIANTS[gid]
    col = old[min(var, len(old) - 1)]
    new = FEET_REPLACE[gid]
    vs = garments[new]["variants"]
    return new, (vs.index(col) if col in vs else 0)


for _gid in FEET_REPLACE:
    del garments[_gid]
for _p in presets:
    for _sex in ("m", "f"):
        for _slot, _e in _p[_sex].items():
            if _e["g"] in FEET_REPLACE:
                _e["g"], _e["v"] = _remap(_e["g"], _e["v"])
for _pr in professions.values():
    for _sex in ("m", "f"):
        for _slot, _e in _pr[_sex].items():
            if _e["g"] in FEET_REPLACE:
                _e["g"], _e["v"] = _remap(_e["g"], _e["v"])
for _iid, _m in items.items():
    if _m.get("g") in FEET_REPLACE:
        _m["g"] = FEET_REPLACE[_m["g"]]
finds = {}
for _gid, _g in garments.items():
    finds.setdefault(_g["item"], []).append(_gid)
for _iid, _looks in ACC_ITEMS.items():
    finds.setdefault(_iid, []).extend(_looks)
# v0.9.0 Carnaval costumes (wardrobe_carnaval.py): worn by the dead of the
# carnival zones and found in the world, never offered on the creation screen
# ("found_only"); they only name new items, so nothing above changes.
import wardrobe_carnaval
wardrobe_carnaval.add(globals())

# Free colour choice on the creation screen: body colour and sole colour.
palettes = {
    "feet": {
        "main": ["#e6e2d8", "#2b2b2e", "#9a9a96", "#b02a2e", "#7a2f2a", "#2f3a5a", "#2f4aa0", "#7aa0c8",
                 "#3e6b3a", "#5a5f4a", "#c9b99a", "#c8902e", "#8a5a32", "#4a3a2a", "#c9a43a", "#d0702a",
                 "#d88aa0", "#6a3a9a"],
        "second": ["#ecebe6", "#d8d4cc", "#1c1c1f", "#8a8a86", "#a0703a", "#2a221c", "#b02a2e", "#2f3a5a"],
    },
}

out = {
    "_doc": ("Character wardrobe (v0.7.2, generated by tools/asset-pipeline/gen_wardrobe.py). garments paint the body sheet "
             "(src/shaders/canvas_char_palette.gdshader) and draw a clothing shell (shell = char_shells name): "
             "cover = [part, v_from, v_to, pattern, param, outer, colour index, colour index 2] with parts 3 torso "
             "4 upper arm 5 forearm 6 hand 7 hips 8 thigh 9 shin 10 foot 12 hood 13 coat tails 14 collar 15 pockets "
             "and patterns 0 solid 1 plaid 2 camo 3 stripes 4 bands 5 open front 6 side stripe 7 sole 8 chest print "
             "9 cuff 10 pocket 11 yoke 12 kangaroo pocket 13 colour block 14 placket 15 dots (param = rows apart; "
             "polka dots, sequins) 16 patchwork - dots and patchwork also use colours 2, 3 and 4 of the variant "
             "(pattern_colors); print = image in "
             "assets/sprites/prints; prints = arm/torso decals [part, rect, colour index]; variants = [colour, colour2] ('none' = "
             "see-through). accessories are overlay sheets coloured per sub-part [main, second, detail, metal] "
             "(#rrggbbaa for clear lenses); hair_clip hides hair above that height code. decals paint a part "
             "(rect = |u-8| from, to, v from, to; skin = only on bare skin; ink = tattoo pattern). items maps found clothing to a look; finds lists every look a found item may have (clothing-store loot picks one); replaced maps removed garment ids to the one that took their place (old saves); palettes are free colour choices per slot on the creation screen ([main, second] colours). "
             "presets and professions are starting looks per sex. Garment 'item' is the item the survivor "
             "starts with when wearing it. found_only pieces (v0.9 Carnaval costumes) are not offered on the "
             "creation screen; zombies wear them and the player finds them."),
    "slots": {"torso": "garment", "torso_outer": "garment", "legs": "garment", "feet": "garment",
              "hands": "garment", "head": "accessory", "eyes": "accessory", "face": "accessory",
              "ears": "accessory", "neck": "accessory", "necklace": "accessory", "vest": "accessory",
              "belt": "accessory", "arm_upper": "decal", "arm_lower": "decal"},
    "hair": [{"id": h, "name": N(p, en)} for h, p, en in HAIR],
    "beards": [{"id": b, "name": N(p, en)} for b, p, en in BEARD],
    "garments": garments, "accessories": acc, "decals": decals, "items": items, "finds": finds,
    "replaced": FEET_REPLACE, "palettes": palettes,
    "presets": presets, "professions": professions,
}
json.dump(out, open(sys.argv[1], "w"), ensure_ascii=False, indent=1)
print(len(garments), "garments", len(acc), "accessories", len(decals), "decals")
