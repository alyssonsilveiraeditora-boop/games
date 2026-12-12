"""Contract checks and the test-scene preview for gen_env.py.

The required-name lists here are transcribed from docs/game/asset-contract.md
section 2 independently of the generators, so a generator typo is caught.

HD (v0.6): the PNGs hold HD x HD texels per logical pixel while every JSON
size, rect and anchor is logical. Geometric checks run on the logical grid:
an atlas is reduced to one pixel per logical pixel (_logical) first.
"""
import json
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ENV = os.path.join(ROOT, "assets", "sprites", "env")
FX = os.path.join(ROOT, "assets", "sprites", "fx")
UI = os.path.join(ROOT, "assets", "sprites", "ui")
with open(os.path.join(ROOT, "assets", "sprites", "hd.json")) as _f:
    HD = int(json.load(_f)["scale"])


def _rng(prefix, n):
    return ["%s_%d" % (prefix, i) for i in range(n)]


FLOOR_NAMES = (_rng("grass", 4) + _rng("grass_dry", 2) + _rng("dirt", 2) + ["mud_0", "sand_0"]
               + _rng("forest_floor", 2) + ["soil_tilled_0", "soil_wet_0"] + _rng("asphalt", 3)
               + ["asphalt_line_x", "asphalt_line_y"] + _rng("asphalt_crack", 2) + _rng("sidewalk", 2)
               + ["parking_0", "parking_line_0"] + _rng("gravel", 2) + _rng("concrete", 2)
               + _rng("wood_floor", 3) + ["tile_kitchen_0", "tile_bathroom_0", "carpet_red_0",
                                          "carpet_blue_0", "carpet_brown_0", "linoleum_0",
                                          "tile_hospital_0", "tile_store_0"]
               + _rng("water", 3) + ["floor_plank_0"])
# v0.9 Brazilian regions (names agreed with the lead in the v0.9 brief)
FLOOR_NAMES += (["calcadao_%s_p%d%d" % (a, i, j) for a in "xy" for i in range(4) for j in range(4)]
                + ["trilho_x_0", "trilho_x_1", "trilho_y_0", "trilho_y_1", "trilho_cruz_x", "trilho_cruz_y"]
                + _rng("brita", 2) + _rng("plataforma", 3) + ["plataforma_borda_%s" % e for e in "nesw"]
                + _rng("piso_vermelhao", 2) + _rng("contrapiso", 2) + _rng("beco", 3)
                + _rng("beco_y", 3) + _rng("beco_liso", 2))

ROOF_NAMES = ["roof_shingle_red", "roof_shingle_gray", "roof_shingle_brown",
              "roof_flat_concrete", "roof_metal", "roof_tar"]
ROOF_NAMES += ["laje", "fibrocimento", "zinco", "trem_teto", "trem_teto_liso"]      # v0.9

WALL_MATS = ["brick_red", "brick_gray", "siding_white", "siding_blue", "siding_green",
             "siding_yellow", "plaster_beige", "plaster_green", "plaster_white", "concrete",
             "metal_shop", "plank"]
WALL_MATS += ["tijolo_baiano", "reboco_amarelo", "reboco_azul", "reboco_rosa", "reboco_verde_agua",
              "trem"]                                                                  # v0.9


def wall_names():
    out = []
    for o in ("n", "w"):
        for m in WALL_MATS:
            for p in ("plain", "window", "window_open", "window_broken", "door_frame"):
                out.append("%s_%s_%s" % (m, o, p))
        for d in ("wood", "white", "metal", "glass", "plank"):
            for s in ("closed", "open"):
                out.append("door_%s_%s_%s" % (d, o, s))
        out += ["barricade_%s_%d" % (o, i) for i in range(1, 5)] + ["barricade_metal_%s" % o]
        out += ["fence_wood_%s" % o, "fence_picket_%s" % o, "fence_chain_%s" % o,
                "fence_wood_%s_gate_closed" % o, "fence_wood_%s_gate_open" % o]
        out += ["crack_%s_%d" % (o, i) for i in range(2)] + ["blood_wall_%s_%d" % (o, i) for i in range(2)]
        # v0.9: metro cab fronts, iron bar fence and gates, graffiti, pillars, window bars
        out += ["trem_frente_%s" % o, "trem_frente_%s_a" % o, "trem_frente_%s_b" % o]
        out += ["grade_ferro_%s" % o, "grade_ferro_%s_gate_closed" % o, "grade_ferro_%s_gate_open" % o]
        out += ["pichacao_%s_%d" % (o, i) for i in range(12)]
        out += ["pilar_%s_0" % o, "pilar_%s_1" % o, "grade_janela_%s" % o]
    return out


# name: (rotations, foot in r0)
def prop_spec():
    s = {}
    four = ["fridge", "stove", "kitchen_counter", "kitchen_sink", "cupboard", "chair", "armchair",
            "wardrobe", "dresser", "nightstand", "bookshelf", "tv_stand", "desk", "toilet",
            "bathroom_sink", "washing_machine", "shelf_store", "shelf_store_empty", "fridge_display",
            "checkout_counter", "freezer_chest", "metal_locker", "filing_cabinet", "office_desk",
            "medical_cabinet", "school_desk", "teacher_desk", "gun_rack", "jail_bed", "workbench",
            "toolbox_cabinet", "shelf_metal", "gas_pump", "bench", "workbench_built", "chair_built",
            "clothes_rack", "shoe_shelf", "accessory_case"]
    for n in four:
        s[n] = (4, (1, 1))
    s.update({"sofa": (4, (2, 1)), "bed_single": (4, (1, 2)), "bed_double": (4, (2, 2)),
              "bathtub": (4, (1, 2)), "hospital_bed": (4, (1, 2)), "dumpster": (4, (2, 1)),
              "bus_stop": (4, (2, 1)), "picnic_table": (4, (2, 1)), "bed_built": (4, (1, 2)),
              "car_lift": (1, (2, 3))})
    one = ["table_wood", "coat_rack", "plant_pot", "lamp_floor", "cash_register", "crate_wood",
           "cardboard_box", "pallet", "tire_stack", "oil_barrel", "street_lamp", "mailbox",
           "fire_hydrant", "trash_can", "traffic_cone", "well", "hay_bale", "log_pile", "rock",
           "tree_pine", "tree_oak", "tree_birch", "tree_dead", "bush", "hedge", "grass_tuft_0",
           "grass_tuft_1", "grass_tuft_2", "flowers", "rain_collector", "generator", "campfire",
           "campfire_lit", "crate_built", "table_built", "trap_spike", "trap_snare", "farm_plot"]
    for n in one:
        s[n] = (1, (1, 1))
    for t in ("tomato", "potato", "cabbage", "carrot", "corn", "strawberry"):
        for st in range(4):
            s["crop_%s_%d" % (t, st)] = (1, (1, 1))
    s.update(BR_PROPS)
    return s


# v0.9 Brazilian regions: favela, street, metro and Carnaval props (env_props_v8)
BR_PROPS = {
    "caixa_dagua_suporte": (1, (1, 1)), "caixa_dagua": (1, (1, 1)), "escada_laje": (4, (1, 2)),
    "poste_eletrico": (4, (1, 1)), "poste_curvo": (4, (1, 1)), "barreira_listrada": (4, (2, 1)),
    "barreira_laranja": (4, (2, 1)), "tijolos_pilha": (2, (1, 1)), "sacos_lixo": (1, (1, 1)),
    "monte_areia": (1, (1, 1)), "conteiner_lixo": (4, (1, 1)), "varal": (4, (1, 2)), "lona": (4, (2, 1)),
    "antena_parabolica": (4, (1, 1)), "cavalete_obra": (4, (1, 1)), "grade_contencao": (4, (1, 1)),
    "lixeira_aramada": (1, (1, 1)), "lixeira_verde": (1, (1, 1)), "banco_concreto": (2, (1, 1)),
    "floreira": (1, (1, 1)), "tambor_transito": (1, (1, 1)), "tampa_bueiro": (1, (1, 1)),
    "grelha_bueiro": (2, (1, 1)), "orelhao": (4, (1, 1)), "catraca": (4, (1, 1)),
    "placa_metro": (4, (2, 1)), "placa_estacao": (4, (2, 1)), "cobertura_estacao": (4, (2, 1)),
    "bilheteria": (4, (2, 1)), "banco_estacao": (4, (2, 1)), "grade_plataforma": (4, (1, 1)),
    "caixa_som": (4, (1, 1)), "mascara_gigante": (4, (1, 1)), "faixa_carnaval": (4, (1, 1)),
}


VEHICLE_NAMES = ["sedan_red", "sedan_blue", "sedan_white", "sedan_black", "pickup_green",
                 "pickup_gray", "van_white", "police", "wreck_burnt",
                 # v0.9 Brazilian vehicles (env_vehicles_br, pages vehicles_br*.png)
                 "popular_branco", "popular_vermelho", "popular_azul", "perua_azul", "perua_laranja",
                 "perua_creme", "moto_vermelha", "moto_preta", "moto_azul", "moto_entrega",
                 "trio_eletrico"]

# logical sizes (the PNGs are HD times larger)
FX_FILES = {**{"blood_%d.png" % i: None for i in range(6)},
            "blood_trail_0.png": None, "blood_trail_1.png": None, "glass_shards.png": None,
            "bullet_casing.png": (4, 2), "muzzle_flash.png": (16, 16),
            **{"spark_%d.png" % i: None for i in range(3)},
            **{"fire_%d.png" % i: (32, 48) for i in range(8)},
            **{"smoke_%d.png" % i: (32, 32) for i in range(4)},
            "rain_drop.png": (1, 6), **{"splash_%d.png" % i: None for i in range(3)},
            "light_radial.png": (256, 256), "light_cone.png": (512, 512),
            "shadow_blob.png": (24, 12), "footprint.png": (6, 4),
            **{"confete_%d.png" % i: (32, 16) for i in range(4)},                    # v0.9
            **{"latinhas_%d.png" % i: (32, 16) for i in range(2)}}
# hand-placed pixel sprites keep binary alpha; the drawn ones have smooth edges
BINARY_FX = ("glass_shards", "bullet_casing", "spark_", "footprint")
VEHICLE_HEADINGS = 32          # since v0.5.2


# --------------------------------------------------------------------------
class Report:
    def __init__(self):
        self.errors = []
        self.notes = []

    def err(self, msg):
        self.errors.append(msg)

    def note(self, msg):
        self.notes.append(msg)


def _load(name):
    with open(os.path.join(ENV, name)) as f:
        return json.load(f)


def _img(path):
    return np.array(Image.open(path).convert("RGBA"))


def _logical(arr):
    """One RGBA pixel per logical pixel: the mean of each HD x HD block
    (colour weighted by alpha). Alpha > 0 where any texel of the block is."""
    h, w = arr.shape[0] // HD, arr.shape[1] // HD
    f = arr[:h * HD, :w * HD].astype(np.float32).reshape(h, HD, w, HD, 4)
    al = f[..., 3]
    asum = al.sum((1, 3))
    out = np.zeros((h, w, 4), np.uint8)
    out[..., :3] = np.clip((f[..., :3] * al[..., None]).sum((1, 3)) / np.maximum(asum, 1e-6)[..., None], 0, 255)
    out[..., 3] = np.where(al.max((1, 3)) > 0, np.clip(np.maximum(asum / (HD * HD), 1), 0, 255), 0)
    return out


def _binary_alpha(R, arr, label):
    a = arr[..., 3]
    bad = ((a != 0) & (a != 255)).sum()
    if bad:
        R.err("%s: %d pixels with partial alpha" % (label, bad))


def check_grid(R, js, png, names, fw, fh, binary=True):
    """Grid atlas: logical frame fw x fh, stored HD times larger. Returns the
    JSON and the atlas reduced to logical pixels."""
    d = _load(js)
    hd = _img(os.path.join(ENV, png))
    if d.get("frame_size") != [fw, fh]:
        R.err("%s frame_size %s" % (js, d.get("frame_size")))
    miss = [n for n in names if n not in d["frames"]]
    if miss:
        R.err("%s missing %s" % (js, miss))
    cols = d["columns"]
    if hd.shape[1] != cols * fw * HD or hd.shape[0] % (fh * HD):
        R.err("%s atlas size %s not a multiple of the HD frame" % (png, hd.shape))
    if binary:
        _binary_alpha(R, hd, png)
    img = _logical(hd)
    for n, i in d["frames"].items():
        r, c = divmod(i, cols)
        fr = img[r * fh:(r + 1) * fh, c * fw:(c + 1) * fw]
        if fr.shape[:2] != (fh, fw) or not (fr[..., 3] > 0).any():
            R.err("%s frame %s empty/outside atlas" % (png, n))
    return d, img


def floor_mask(n=1):
    """The 64x32 floor diamond sampled n times per logical pixel."""
    py, px = np.mgrid[0:32 * n, 0:64 * n]
    sx = (px + 0.5) / n - 32
    sy = (py + 0.5) / n
    x = (sx / 32 + sy / 16) / 2
    y = (sy / 16 - sx / 32) / 2
    return (x >= 0) & (x < 1) & (y >= 0) & (y < 1)


def _grow(mask):
    g = mask.copy()
    g[:, 1:] |= mask[:, :-1]
    g[:, :-1] |= mask[:, 1:]
    g[1:, :] |= mask[:-1, :]
    g[:-1, :] |= mask[1:, :]
    return g


def _tile_frames(R, js, png, names):
    """Floor/roof atlas since v0.6: frames are the 64x32 diamond plus a gutter
    of `diamond[0]` logical px on every side (frame_size 64+2g x 32+2g)."""
    d0 = _load(js)
    g = int(d0.get("diamond", [0])[0])
    if d0.get("diamond") != [g, g, 64, 32] or g < 1:
        R.err("%s diamond %s, expected [g, g, 64, 32] with a gutter g >= 1" % (js, d0.get("diamond")))
    d, img = check_grid(R, js, png, names, 64 + 2 * g, 32 + 2 * g, binary=False)
    hd = _img(os.path.join(ENV, png))
    fw, fh = (64 + 2 * g) * HD, (32 + 2 * g) * HD
    for n, i in d["frames"].items():
        r, c = divmod(i, d["columns"])
        yield n, d, g, hd[r * fh:(r + 1) * fh, c * fw:(c + 1) * fw]


def check_floors(R):
    """Each floor frame is opaque: the diamond and its gutter (the pattern
    continued) so the smooth filter never reaches a transparent texel."""
    k = 0
    for n, d, g, fr in _tile_frames(R, "floors.json", "floors.png", FLOOR_NAMES):
        k += 1
        if (fr[..., 3] != 255).any():
            R.err("floor %s has transparent texels" % n)
    R.note("floors: %d frames, opaque with a gutter around the diamond" % k)


def _frame_diamond(n, g, grow):
    """Samples (n per logical px) of a gutter-g frame inside the diamond
    grown by `grow` tile units."""
    py, px = np.mgrid[0:(32 + 2 * g) * n, 0:(64 + 2 * g) * n]
    sx = (px + 0.5) / n - g - 32
    sy = (py + 0.5) / n - g
    x = (sx / 32 + sy / 16) / 2
    y = (sy / 16 - sx / 32) / 2
    return (x >= -grow) & (x < 1 + grow) & (y >= -grow) & (y < 1 + grow)


def check_roofs(R):
    """A roof frame covers its diamond: alpha 255 inside it, 0 beyond the
    one-texel anti-seam rim (diamond grown by a few texels in tile units)."""
    k = 0
    for n, d, g, fr in _tile_frames(R, "roofs.json", "roofs.png", ROOF_NAMES):
        k += 1
        a = fr[..., 3]
        if (a[_frame_diamond(HD, g, 0.0)] != 255).any():
            R.err("roof %s does not cover its whole diamond" % n)
        if a[~_frame_diamond(HD, g, 3.0 / (32 * HD))].any():
            R.err("roof %s draws outside its diamond" % n)
    R.note("roofs: %d frames, diamond covered, nothing outside its rim" % k)


def wall_frame(d, img, name):
    """Logical frame of a wall from the logical (reduced) atlas."""
    i = d["frames"][name]
    r, c = divmod(i, d["columns"])
    return img[r * 112:(r + 1) * 112, c * 80:(c + 1) * 80]


def check_walls(R):
    d, img = check_grid(R, "walls.json", "walls.png", wall_names(), 80, 112)
    if d.get("anchor") != [40, 92]:
        R.err("walls anchor %s" % d.get("anchor"))
    ax, ay = d["anchor"]
    # the base line of a plain wall must run from the anchor 32px right/16px
    # down (n) or 32px left/16px down (w): every pixel just above the line
    # must be wall, and the wall must not reach 3px below it.
    for mat in WALL_MATS:
        for o, sgn in (("n", 1), ("w", -1)):
            fr = wall_frame(d, img, "%s_%s_plain" % (mat, o))
            a = fr[..., 3] > 0
            for t in range(0, 32):
                x = ax + sgn * t + (0 if sgn > 0 else -1)
                y = ay + t // 2          # line y = ay + t/2 (pixel row containing it)
                if not a[y - 1, x]:
                    R.err("wall %s_%s base line gap at t=%d (px %d,%d)" % (mat, o, t, x, y - 1))
                    break
                below = a[y + 3:, x]
                if below.any():
                    R.err("wall %s_%s extends >2px below its base line at t=%d" % (mat, o, t))
                    break
            # end of the run: nothing beyond 32px (+2px thickness)
            xs = np.nonzero(a.any(0))[0]
            lo, hi = (ax - 3, ax + 34) if sgn > 0 else (ax - 34, ax + 3)
            if xs.min() < lo or xs.max() > hi:
                R.err("wall %s_%s horizontal extent %d..%d outside %d..%d" % (mat, o, xs.min(), xs.max(), lo, hi))
            ys = np.nonzero(a.any(1))[0]
            if ys.min() > ay - 80 or ys.min() < ay - 84:
                R.err("wall %s_%s top at %d, expected ~%d (80px)" % (mat, o, ys.min(), ay - 81))
    R.note("walls: %d frames; base lines of all %d plain n/w walls start at the anchor and run 32px/16px"
           % (len(d["frames"]), 2 * len(WALL_MATS)))


def check_props(R):
    d = _load("props.json")
    spec = prop_spec()
    hd_pages = [_img(os.path.join(ENV, p)) for p in d["pages"]]
    for i, pg in enumerate(hd_pages):
        if pg.shape[0] > 2048 * HD or pg.shape[1] > 2048 * HD:
            R.err("props_%d too large %s" % (i, pg.shape))
        _binary_alpha(R, pg, "props_%d" % i)
    pages = [_logical(pg) for pg in hd_pages]
    for n, (rot, foot) in spec.items():
        if n not in d["props"]:
            R.err("props.json missing %s" % n)
            continue
        e = d["props"][n]
        if e["rotations"] != rot or len(e["frames"]) != rot:
            R.err("prop %s rotations %s/%d frames, expected %d" % (n, e["rotations"], len(e["frames"]), rot))
        for r, f in enumerate(e["frames"]):
            exp = list(foot) if r % 2 == 0 else [foot[1], foot[0]]
            if f["foot"] != exp:
                R.err("prop %s r%d foot %s expected %s" % (n, r, f["foot"], exp))
            x, y, w, h = f["rect"]
            pg = pages[f["page"]]
            if x + w > pg.shape[1] or y + h > pg.shape[0]:
                R.err("prop %s r%d rect outside page" % (n, r))
            elif not (pg[y:y + h, x:x + w, 3] > 0).any():
                R.err("prop %s r%d empty" % (n, r))
    # footprint alignment: a 1-tile prop that fills its tile at ground level
    # (pallet) must cover the floor diamond exactly when placed at the anchor
    f = d["props"]["pallet"]["frames"][0]
    x, y, w, h = f["rect"]
    spr = pages[f["page"]][y:y + h, x:x + w, 3] > 0
    ax, ay = f["anchor"]
    canvas = np.zeros((200, 200), bool)
    ox, oy = 100 - ax, 100 - ay
    canvas[oy:oy + h, ox:ox + w] = spr
    dm = floor_mask()
    region = canvas[100:132, 68:132]       # floor tile placed with top vertex at (100,100)
    below = canvas[133:, :].any()
    cover = (region & dm).sum() / dm.sum()
    if cover < 0.6 or below:
        R.err("pallet footprint misaligned with the floor tile (cover %.2f, below=%s)" % (cover, below))
    # bottom vertex: the lowest pixel of a full-tile prop must sit at the
    # diamond's bottom vertex row (+1 for the outline)
    ys = np.nonzero(canvas.any(1))[0]
    if not (131 <= ys.max() <= 132):
        R.err("pallet lowest pixel row %d, expected 131/132" % ys.max())
    R.note("props: %d props, %d pages; pallet covers %.0f%% of the floor diamond, bottom row %d (vertex row 131)"
           % (len(d["props"]), len(pages), cover * 100, ys.max()))


def check_vehicles(R):
    d = _load("vehicles.json")
    hd_pages = [_img(os.path.join(ENV, p)) for p in d["pages"]]
    for i, pg in enumerate(hd_pages):
        _binary_alpha(R, pg, d["pages"][i])
    pages = [_logical(pg) for pg in hd_pages]
    for n in VEHICLE_NAMES:
        if n not in d["models"]:
            R.err("vehicles.json missing %s" % n)
            continue
        e = d["models"][n]
        if len(e["frames"]) != VEHICLE_HEADINGS:
            R.err("vehicle %s has %d frames, expected %d" % (n, len(e["frames"]), VEHICLE_HEADINGS))
        for k, f in enumerate(e["frames"]):
            x, y, w, h = f["rect"]
            if not (pages[f["page"]][y:y + h, x:x + w, 3] > 0).any():
                R.err("vehicle %s frame %d empty" % (n, k))
    R.note("vehicles: %d models x %d headings" % (len(d["models"]), VEHICLE_HEADINGS))


def check_fx(R):
    for n, size in FX_FILES.items():
        p = os.path.join(FX, n)
        if not os.path.exists(p):
            R.err("missing fx %s" % n)
            continue
        a = _img(p)
        if a.shape[0] % HD or a.shape[1] % HD:
            R.err("fx %s size %sx%s not a multiple of %d" % (n, a.shape[1], a.shape[0], HD))
        elif size and (a.shape[1] // HD, a.shape[0] // HD) != size:
            R.err("fx %s logical size %sx%s expected %s" % (n, a.shape[1] // HD, a.shape[0] // HD, size))
        if any(n.startswith(k) for k in BINARY_FX):
            _binary_alpha(R, a, n)
    p = os.path.join(UI, "menu_bg.png")
    if not os.path.exists(p):
        R.err("missing ui/menu_bg.png")
    else:
        a = _img(p)
        if a.shape[:2] != (360, 640):
            R.err("menu_bg size %s" % (a.shape,))
    R.note("fx: %d files + menu_bg" % len(FX_FILES))


CHECKS = [("floors", check_floors), ("walls", check_walls), ("roofs", check_roofs),
          ("props", check_props), ("vehicles", check_vehicles), ("fx", check_fx)]


def run_all(only=()):
    R = Report()
    for name, fn in CHECKS:
        if only and name not in only:
            continue
        try:
            fn(R)
        except FileNotFoundError as e:
            R.err("%s: %s" % (name, e))
    for n in R.notes:
        print("  ok   ", n)
    for e in R.errors:
        print("  FAIL ", e)
    print("checks: %d errors" % len(R.errors))
    return not R.errors


# --------------------------------------------------------------------------
# preview scene, assembled ONLY from the JSON anchors
# --------------------------------------------------------------------------
class Scene:
    def __init__(self, w, h, ox, oy):
        self.img = np.zeros((h, w, 4), np.uint8)
        self.img[...] = (24, 24, 28, 255)
        self.ox, self.oy = ox, oy
        self.items = []

    def scr(self, x, y, z=0.0):
        return self.ox + 32 * (x - y), self.oy + 16 * (x + y) - 32 * z

    def blit(self, src, sx, sy):
        h, w = src.shape[:2]
        x0, y0 = int(round(sx)), int(round(sy))
        H, W = self.img.shape[:2]
        xa, ya = max(0, x0), max(0, y0)
        xb, yb = min(W, x0 + w), min(H, y0 + h)
        if xb <= xa or yb <= ya:
            return
        s = src[ya - y0:yb - y0, xa - x0:xb - x0]
        a = s[..., 3:4].astype(np.float32) / 255.0
        d = self.img[ya:yb, xa:xb]
        d[..., :3] = (s[..., :3] * a + d[..., :3] * (1 - a)).astype(np.uint8)

    def add(self, key, fn):
        self.items.append((key, fn))

    def flush(self):
        for _, fn in sorted(self.items, key=lambda t: t[0]):
            fn()
        self.items = []


def preview(path):
    fl = _load("floors.json")
    fimg = _logical(_img(os.path.join(ENV, "floors.png")))
    wl = _load("walls.json")
    wimg = _logical(_img(os.path.join(ENV, "walls.png")))
    pr = _load("props.json")
    pimgs = [_logical(_img(os.path.join(ENV, p))) for p in pr["pages"]]
    vh = _load("vehicles.json") if os.path.exists(os.path.join(ENV, "vehicles.json")) else None
    vimgs = [_logical(_img(os.path.join(ENV, p))) for p in vh["pages"]] if vh else []
    S = Scene(700, 470, 340, 110)

    def floor(name, x, y):
        i = fl["frames"][name]
        r, c = divmod(i, fl["columns"])
        fw, fh = fl["frame_size"]
        g = fl["diamond"][0]
        fr = fimg[r * fh + g:r * fh + g + 32, c * fw + g:c * fw + g + 64].copy()
        fr[~floor_mask(), 3] = 0
        sx, sy = S.scr(x, y)
        S.blit(fr, sx - 32, sy)

    def wall(name, x, y):
        fr = wall_frame(wl, wimg, name)
        sx, sy = S.scr(x, y)
        S.blit(fr, sx - wl["anchor"][0], sy - wl["anchor"][1])

    def prop(name, x, y, r=0):
        f = pr["props"][name]["frames"][r]
        x0, y0, w, h = f["rect"]
        spr = pimgs[f["page"]][y0:y0 + h, x0:x0 + w]
        sx, sy = S.scr(x, y)
        S.blit(spr, sx - f["anchor"][0], sy - f["anchor"][1])

    def vehicle(name, cx, cy, k):
        f = vh["models"][name]["frames"][k]
        x0, y0, w, h = f["rect"]
        spr = vimgs[f["page"]][y0:y0 + h, x0:x0 + w]
        sx, sy = S.scr(cx, cy)
        S.blit(spr, sx - f["anchor"][0], sy - f["anchor"][1])

    rng = np.random.default_rng(3)
    for x in range(-2, 11):
        for y in range(-2, 10):
            if 1 <= x <= 5 and 1 <= y <= 5:
                nm = "tile_kitchen_0" if (x >= 3 and y == 1) else "wood_floor_%d" % rng.integers(3)
            elif x == 6:
                nm = "sidewalk_%d" % rng.integers(2)
            elif x == 8:
                nm = "asphalt_line_y"
            elif x in (7, 9):
                nm = "asphalt_%d" % rng.integers(3) if rng.random() > 0.2 else "asphalt_crack_%d" % rng.integers(2)
            elif x == 10:
                nm = "sidewalk_%d" % rng.integers(2)
            elif y in (0, 6) and x >= 0:
                nm = "sidewalk_%d" % rng.integers(2)
            else:
                nm = "grass_%d" % rng.integers(4) if rng.random() > 0.15 else "dirt_%d" % rng.integers(2)
            floor(nm, x, y)
    # draw-order key: (x + y of the item's centre, tie-break)
    nwalls = {1: "brick_red_n_plain", 2: "brick_red_n_window", 3: "brick_red_n_plain",
              4: "brick_red_n_window_broken", 5: "brick_red_n_plain"}
    wwalls = {1: "brick_red_w_window", 2: "brick_red_w_plain", 3: "brick_red_w_door_frame",
              4: "brick_red_w_plain", 5: "brick_red_w_window_open"}
    for x, n in nwalls.items():
        S.add((x + 0.5 + 1, 0), lambda n=n, x=x: wall(n, x, 1))
    for y, n in wwalls.items():
        S.add((1 + y + 0.5, 0), lambda n=n, y=y: wall(n, 1, y))
    S.add((1 + 3 + 0.5, 1), lambda: wall("door_wood_w_open", 1, 3))
    S.add((1 + 4 + 0.5, 1), lambda: wall("barricade_w_2", 1, 4))
    S.add((1 + 2 + 0.5, 1), lambda: wall("blood_wall_w_0", 1, 2))
    S.add((3 + 0.5 + 1, 1), lambda: wall("crack_n_1", 3, 1))

    def P(name, x, y, r=0):
        f = pr["props"][name]["frames"][r]["foot"]
        S.add((x + y + (f[0] + f[1]) / 2.0, 2), lambda: prop(name, x, y, r))
    P("kitchen_counter", 3, 1)
    P("fridge", 4, 1)
    P("stove", 5, 1)
    P("bookshelf", 1, 2, 1)
    P("sofa", 3, 5, 2)
    P("table_wood", 3, 3)
    P("chair", 3, 2, 0)
    P("chair", 4, 3, 3)
    P("lamp_floor", 1, 1)
    P("plant_pot", 5, 4)
    P("tree_oak", -1, 7)
    P("tree_pine", -2, 2)
    P("bush", 0, 5)
    P("trash_can", 6, 2)
    P("fire_hydrant", 6, 4)
    P("street_lamp", 6, 6)
    P("grass_tuft_0", 0, 3)
    P("flowers", -1, 4)
    if vh:
        S.add((7.6 + 3.0, 3), lambda: vehicle("sedan_red", 7.6, 3.0, 4))
        S.add((9.2 + 7.0, 3), lambda: vehicle("wreck_burnt", 9.2, 7.0, 13))
    S.flush()
    out = S.img
    Image.fromarray(out).resize((out.shape[1] * 3, out.shape[0] * 3), Image.NEAREST).save(path)
    print("preview ->", path)
