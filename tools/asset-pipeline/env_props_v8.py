"""Prop voxel models added in v0.9 for the Brazilian regions (asset contract
section 2.4): favela and street furniture, the surface metro station and the
Carnaval decorations, modelled after the user's reference sheets.

Registered after the v0.7.3 props so the per-prop noise seeds of every
existing model stay unchanged. Same conventions as env_props: r0 front faces
world +y, footprint x in [0, 16 fx), y in [0, 16 fy), z up from the floor,
1 voxel = 1/16 m. Props with more than one rotation use pad=0 (rot90 puts
the footprint back at the origin). Text on signs is rasterised from the
stroke letters of env_br_text (no font files).
"""
import numpy as np

import env_br_text as txt
from env_kit import fbm3, ihash
from env_props import prop, wear

# ---- palette (base colours before shading) -----------------------------------------
CONC = (160, 152, 136)          # light cast concrete (as the favela wall beams)
CONC_D = (128, 120, 106)
CONC_L = (188, 178, 158)
TANK = (38, 82, 172)            # the blue polyethylene water tank of the sheets
TANK_D = (28, 60, 130)
PVC = (196, 196, 188)
IRON = (54, 58, 62)
STEEL = (150, 156, 160)
STEEL_D = (96, 102, 108)
GALV = (178, 182, 184)
POLE_WOOD = (104, 74, 50)
BLACK = (34, 34, 38)
ORANGE = (232, 112, 32)
YELLOW = (240, 196, 40)
WHITE = (226, 226, 220)
GREEN_BIN = (52, 126, 62)
BRICK = (182, 90, 50)
RUST = (116, 64, 38)
MOSS = (70, 84, 46)
METRO_BLUE = (34, 68, 160)
METRO_POST = (58, 68, 86)
BENCH_WOOD = (204, 124, 52)
GOLD = (232, 172, 44)
PURPLE = (120, 52, 160)
PINK = (226, 70, 150)
CARNIVAL = [(120, 52, 160), (232, 172, 44), (226, 70, 150), (40, 160, 90), (40, 110, 210), (236, 96, 40),
            (240, 220, 60)]
CLOTHES = [(40, 90, 180), (190, 40, 40), (240, 200, 50), (230, 230, 222), (60, 150, 80), (230, 120, 160),
           (250, 140, 40), (90, 60, 150)]


def sign_text(m, text, x0, x1, ztop, height, ylo, yhi, col, r=0.55, mirror=False, gap=txt.GAP):
    """Paint `text` on the cells of a sign face lying in ylo < Y < yhi:
    letters `height` voxels tall from z = ztop down, centred between x0 and
    x1 (squeezed to fit). `mirror` writes it for a face seen from -y."""
    segs, w = txt.layout(text, gap)
    sy = height / 6.0
    sx = min(sy, (x1 - x0) / max(w, 1e-6))
    ox = (x0 + x1) / 2.0 - w * sx / 2.0
    t = txt.transform(segs, sx, sy, ox, 0.0)
    sel = (m.m > 0) & (m.Y > ylo) & (m.Y < yhi) & (m.X > x0 - 1) & (m.X < x1 + 1)
    idx = np.nonzero(sel)
    X = m.X[idx]
    if mirror:
        X = (x0 + x1) - X
    d = txt.field(t, X, ztop - m.Z[idx])
    hit = d < r
    mask = np.zeros(m.shape, bool)
    mask[tuple(a[hit] for a in idx)] = True
    m.put(mask, col, n=0.02, paint=True)


def tank(m, cx, cy, z0, rb=6.0, rt=6.8, hb=12):
    """Blue polyethylene water tank (caixa d'água): tapered ribbed body, a
    rib band, a wide conical lid with radial ribs and a knob."""
    X, Y, Z = m.X - cx, m.Y - cy, m.Z
    rr = np.sqrt(X ** 2 + Y ** 2)
    k = np.clip((Z - z0) / hb, 0, 1)
    body = (Z > z0) & (Z < z0 + hb) & (rr <= rb + (rt - rb) * k)
    m.put(body, TANK, n=0.015)
    band = body & ((np.abs(Z - (z0 + hb * 0.62)) < 0.6) | (np.abs(Z - (z0 + 1.0)) < 0.5))
    m.put(band & (rr > rb + (rt - rb) * k - 1.2), TANK_D, n=0.01, paint=True)
    lid_r = rt + 0.7
    lid = (Z >= z0 + hb) & (Z < z0 + hb + 3.4) & (rr <= lid_r - (Z - z0 - hb) * 1.9)
    m.put(lid, (44, 92, 186), n=0.015)
    th = np.arctan2(Y, X)
    ph = (th / (2 * np.pi) * 20) % 1.0
    rib = lid & (ph < 0.16) & (rr > 1.8) & (Z > z0 + hb + 0.5)
    m.put(rib, (80, 130, 220), n=0.01, paint=True)
    m.put(lid & (Z < z0 + hb + 0.6), TANK_D, n=0.01, paint=True)                    # lid rim
    m.cyl(cx, cy, 1.2, z0 + hb + 2.5, z0 + hb + 4.2, (60, 104, 196), n=0.01)         # knob


@prop("caixa_dagua_suporte", rot=1, h=50)
def caixa_dagua_suporte(m, r):
    """Blue water tank on a grey concrete stand (four legs and a slab), the
    outlet pipe running down a leg, as in the sheets."""
    for x, y in ((1.5, 1.5), (12.5, 1.5), (1.5, 12.5), (12.5, 12.5)):
        m.box(x, y, 0, x + 2, y + 2, 25, CONC, n=0.07)
    m.box(0.5, 0.5, 25, 15.5, 15.5, 28, CONC, n=0.06)
    m.box(0.5, 0.5, 25, 15.5, 15.5, 26, CONC_D, n=0.04, paint=True)
    m.box(1, 1, 10, 15, 2, 11.5, CONC_D, n=0.05)                         # tie beams
    m.box(1, 14, 10, 15, 15, 11.5, CONC_D, n=0.05)
    tank(m, 8, 8, 28, 6.0, 6.8, 11)
    m.cyly(11, 30, 0.8, 13, 16, PVC, n=0.02)                              # outlet
    m.cyl(11, 15.4, 0.7, 6, 30.5, PVC, n=0.02)
    m.cyly(4, 39, 0.6, 13, 16, (90, 90, 90), n=0.02)                      # float inlet
    m.stain((80, 84, 70), 0.55, 0.3, 0.58, 0.78, mats=None, seed=4, zmax=26)
    m.stain(MOSS, 0.6, 0.3, 0.6, 0.8, zmax=4)
    wear(m, 0.16, 8, 0.1)


@prop("caixa_dagua", rot=1, h=22)
def caixa_dagua(m, r):
    """The same blue water tank standing on the ground on two timber bearers."""
    m.box(2, 4, 0, 14, 6, 1.5, POLE_WOOD, n=0.08, grain=0)
    m.box(2, 10, 0, 14, 12, 1.5, POLE_WOOD, n=0.08, grain=0)
    tank(m, 8, 8, 1.5, 6.0, 6.8, 11)
    m.cyly(11, 3, 0.8, 13, 16, PVC, n=0.02)
    m.cyl(14.5, 15, 0.8, 0, 3.6, PVC, n=0.02)
    wear(m, 0.18, 5, 0.1)


@prop("escada_laje", foot=(1, 2), h=44)
def escada_laje(m, r):
    """External concrete stair of a favela house rising from the front
    (y = 32) to the roof slab at the back (y = 0, 2.5 m up), a solid flight
    with the open side filled with orange brick under a concrete stringer;
    the -x side goes against the house wall."""
    steps, rise, run = 10, 4.0, 3.0
    for i in range(steps):
        y1 = 32 - i * run
        z1 = (i + 1) * rise
        m.box(1, y1 - run, 0, 15, y1, z1, BRICK, n=0.08)
        m.box(1, y1 - run, z1 - 1.5, 15, y1, z1, CONC_L, n=0.07)               # tread
        m.box(1, y1 - 0.8, z1 - rise, 15, y1, z1, CONC, n=0.06)                # riser
    m.box(1, 0, 0, 15, 2.5, 40, BRICK, n=0.08)                                  # landing
    m.box(1, 0, 38.5, 15, 2.5, 40, CONC_L, n=0.06)
    # brick courses on the open +x side, a concrete stringer along the slope
    X, Y, Z = m.X, m.Y, m.Z
    side = (m.m > 0) & (X > 13.5)
    course = (np.floor(Z / 2.0) % 2).astype(int)
    joint = ((Z % 2.0) < 0.5) | ((((Y + course * 2.0) % 4.0)) < 0.5)
    m.put(side & joint, (150, 146, 136), n=0.06, paint=True)
    top_z = np.minimum((32 - Y) / run * rise + rise, 40)
    m.put(side & (Z > top_z - 4.5), CONC, n=0.07, paint=True)
    m.put((m.m > 0) & (Z < 3.5) & (X > 13.5), CONC_D, n=0.07, paint=True)     # footing
    m.stain(MOSS, 0.6, 0.3, 0.6, 0.8, zmax=5)
    wear(m, 0.16, 10, 0.12)


@prop("poste_eletrico", h=96)
def poste_eletrico(m, r):
    """Wooden utility pole on a concrete base with yellow and white warning
    bands, a crossarm with insulators, a transformer can on a bracket and a
    tangle of black cables (the 'gatos') wound round it and hanging down."""
    m.box(5, 5, 0, 11, 11, 3, CONC, n=0.06)
    m.cyl(8, 8, 1.6, 3, 92, POLE_WOOD, n=0.08, grain=2)
    for z0, col in ((12, YELLOW), (15, WHITE), (18, YELLOW)):
        m.put(((m.X - 8) ** 2 + (m.Y - 8) ** 2 <= 1.7 ** 2) & (m.Z > z0) & (m.Z < z0 + 3) & (m.m > 0),
              col, n=0.03, paint=True)
    m.box(0.5, 7, 86, 15.5, 9, 88, (96, 70, 48), n=0.06, grain=0)               # crossarm
    m.seg((8, 8, 80), (3, 8, 86), 0.5, STEEL_D)
    m.seg((8, 8, 80), (13, 8, 86), 0.5, STEEL_D)
    for x in (1.5, 5, 11, 14.5):
        m.cyl(x, 8, 0.8, 88, 90.5, (200, 210, 206), n=0.02)                     # insulators
        m.cyl(x, 8, 1.1, 89, 89.6, (200, 210, 206), n=0.02)
    # transformer on a bracket at the +y side
    m.box(7, 9, 70, 9, 11, 72, STEEL_D, n=0.03)
    m.cyl(8, 12.8, 2.8, 61, 72, (150, 156, 154), n=0.04)
    m.cyl(8, 12.8, 3.0, 72, 73, (120, 126, 124), n=0.03)
    m.box(5.2, 12, 64, 5.8, 13.6, 70, (110, 116, 114), n=0.02)                  # cooling fins
    m.box(10.2, 12, 64, 10.8, 13.6, 70, (110, 116, 114), n=0.02)
    for bx in (7, 9):
        m.cyl(bx, 12.8, 0.5, 73, 75.5, (190, 200, 196), n=0)
    m.seg((7, 12.8, 75), (5, 8, 87), 0.3, BLACK)
    m.seg((9, 12.8, 75), (11, 8, 87), 0.3, BLACK)
    # cable tangle and drooping stubs
    rng = np.random.default_rng(81)
    for k in range(5):
        z = 74 + k * 1.6 + rng.uniform(-0.4, 0.4)
        th = (m.X - 8) ** 2 + (m.Y - 8) ** 2
        ring = (th > 1.6 ** 2) & (th < 2.3 ** 2) & (np.abs(m.Z - z - 0.4 * np.sin(np.arctan2(m.Y - 8, m.X - 8) * 2 + k)) < 0.45)
        m.put(ring, BLACK, n=0.08)
    for x0, y_end, z_end in ((1.5, 15.5, 76), (14.5, 0.5, 78), (1.5, 0.5, 72), (14.5, 15.5, 70)):
        mid = ((x0 + 8) / 2, (8 + y_end) / 2, z_end - 4)
        m.seg((x0, 8, 88), mid, 0.3, BLACK)
        m.seg(mid, (x0 * 0.7 + 8 * 0.3, y_end, z_end), 0.3, BLACK)
    m.seg((8, 9.5, 74), (8, 15.5, 58), 0.3, BLACK)                             # cable down to a house
    m.stain((70, 60, 50), 0.4, 0.3, 0.6, 0.8, seed=6)
    wear(m, 0.15, 12, 0.08)


@prop("poste_curvo", h=84)
def poste_curvo(m, r):
    """Modern street light: grey steel pole on a round base, the top bent
    over towards the front with a flat lamp head glowing underneath."""
    m.cyl(8, 6, 2.6, 0, 1.5, STEEL_D, n=0.03)
    m.cyl(8, 6, 1.9, 1.5, 8, STEEL, n=0.04)
    m.cyl(8, 6, 2.1, 7.5, 8.5, STEEL_D, n=0.02)
    m.cyl(8, 6, 1.15, 8, 72, STEEL, n=0.04)
    pts = [(8, 6 + 5.5 * (1 - np.cos(a)), 72 + 5.5 * np.sin(a)) for a in np.linspace(0, np.pi / 2, 7)]
    for p0, p1 in zip(pts[:-1], pts[1:]):
        m.seg(p0, p1, 1.05, STEEL, n=0.03)
    m.seg((8, 11.5, 77.5), (8, 13.5, 77.5), 1.0, STEEL, n=0.03)
    m.ell(8, 13.6, 77.4, 2.6, 2.6, 1.6, (120, 126, 130), n=0.03)                 # head
    m.put(((m.X - 8) ** 2 / 2.2 ** 2 + (m.Y - 13.6) ** 2 / 2.2 ** 2 <= 1) & (m.Z > 75.5) & (m.Z < 76.4),
          (255, 226, 140), n=0, emit=True)
    m.box(7, 4.5, 2, 9, 5, 6, (110, 114, 118), n=0.02)                         # service hatch
    m.stain(RUST, 0.35, 0.3, 0.64, 0.8, seed=5)
    wear(m, 0.16, 10, 0.06)


def jersey(m, x0, x1, col, h=14.0):
    """Jersey barrier profile along x: wide foot, sloped face, narrow top."""
    X, Y, Z = m.X, m.Y, m.Z
    half = np.where(Z < 2, 5.2, np.where(Z < 5, 5.2 - (Z - 2) * 0.75, 3.0 - (Z - 5) * 0.08))
    mask = (X > x0) & (X < x1) & (np.abs(Y - 8) <= half) & (Z < h)
    m.put(mask, col, n=0.06)
    return mask


@prop("barreira_listrada", foot=(2, 1), h=16)
def barreira_listrada(m, r):
    """Concrete jersey barrier with yellow and black hazard stripes on the
    lower half of both faces and lifting slots at the foot."""
    body = jersey(m, 0.5, 31.5, CONC)
    X, Y, Z = m.X, m.Y, m.Z
    face = body & (np.abs(Y - 8) > 2.4) & (Z > 1.5) & (Z < 8)
    stripe = (np.floor((X + Z * 1.0) / 3.0) % 2) == 0
    m.put(face & stripe, YELLOW, n=0.05, paint=True)
    m.put(face & ~stripe, (30, 30, 32), n=0.05, paint=True)
    m.cutbox(6, 2, 0, 10, 14, 1.5)
    m.cutbox(22, 2, 0, 26, 14, 1.5)
    m.put(body & (np.abs(X - 16) < 0.4), CONC_D, n=0.02, paint=True)             # joint
    m.stain((110, 104, 92), 0.6, 0.35, 0.6, 0.8, seed=3)
    wear(m, 0.2, 6, 0.14)


@prop("barreira_laranja", foot=(2, 1), h=16)
def barreira_laranja(m, r):
    """Orange water-filled plastic road barrier with moulded slots and a
    pale fill cap, interlocking lugs at the ends."""
    body = jersey(m, 1, 31, ORANGE, h=13.5)
    X, Y, Z = m.X, m.Y, m.Z
    for x0 in (4, 11.5, 19, 26.5):
        m.cutbox(x0, 0, 6.5, x0 + 2.5, 16, 11.5)                                 # through slots
    m.put(body & (Z > 12.5), (244, 136, 56), n=0.03, paint=True)
    m.cyl(16, 8, 1.4, 13, 14.5, (236, 230, 210), n=0.02)
    for x0, x1 in ((0, 1.5), (30.5, 32)):
        m.box(x0, 6, 3, x1, 10, 11, (210, 96, 26), n=0.04)
    m.put(body & (Z < 1.5), (200, 92, 26), n=0.04, paint=True)
    wear(m, 0.22, 5, 0.12)


@prop("tijolos_pilha", rot=2, h=12)
def tijolos_pilha(m, r):
    """Stack of orange tijolo baiano blocks (holes showing at the ends), a
    few taken from the top and one broken on the ground."""
    rng = np.random.default_rng(87)
    bw, bd, bh = 5.0, 3.0, 2.8
    for k in range(3):
        for j in range(3):
            for i in range(2):
                if k == 2 and rng.random() < 0.4:
                    continue
                x0, y0, z0 = 2 + i * (bw + 0.3), 3 + j * (bd + 0.3), k * (bh + 0.2)
                tone = 0.86 + 0.24 * rng.random()
                col = tuple(np.array(BRICK) * tone)
                m.box(x0, y0, z0, x0 + bw, y0 + bd, z0 + bh, col, n=0.06)
                for hz in (0.7, 1.7):
                    for hy in (0.6, 1.8):
                        for ex in (x0, x0 + bw - 0.5):
                            m.box(ex, y0 + hy, z0 + hz, ex + 0.5, y0 + hy + 0.6, z0 + hz + 0.6,
                                  tuple(np.array(col) * 0.35), n=0, paint=True)
    m.box(12.5, 10, 0, 15, 14, 2.2, tuple(np.array(BRICK) * 0.9), n=0.1)         # broken half
    m.box(12, 4, 0, 14, 6, 1, (150, 140, 126), n=0.2)                             # crumbs
    wear(m, 0.15, 4, 0.1)


@prop("sacos_lixo", rot=1, h=12)
def sacos_lixo(m, r):
    """Black and green rubbish bags, tied at the top, one torn."""
    def bag(cx, cy, rx, ry, rz, col):
        m.ell(cx, cy, rz * 0.9, rx, ry, rz, col, n=0.05)
        m.ell(cx, cy, rz * 1.75, rx * 0.35, ry * 0.35, rz * 0.35, col, n=0.05)
        m.seg((cx, cy, rz * 1.9), (cx - 1.2, cy + 0.5, rz * 2.3), 0.45, col)
        m.seg((cx, cy, rz * 1.9), (cx + 1.1, cy - 0.4, rz * 2.35), 0.45, col)
        sh = (m.m > 0) & (((m.X - cx + rx * 0.35) ** 2 + (m.Y - cy - ry * 0.3) ** 2) < (rx * 0.35) ** 2) & (m.Z > rz)
        m.put(sh, tuple(np.minimum(np.array(col) * 1.8 + 30, 255)), n=0.05, paint=True)
    bag(5, 6, 4.2, 4.0, 4.3, (28, 28, 32))
    bag(11, 10, 3.6, 3.4, 3.8, (66, 132, 56))
    bag(10.5, 4.5, 3.0, 2.8, 3.0, (36, 36, 40))
    m.box(3, 11, 0, 7, 14, 1, (150, 140, 118), n=0.2)                              # spilled litter
    m.box(7, 13, 0, 9, 15, 1, (190, 60, 50), n=0.1)
    wear(m, 0.12, 4, 0.06)


@prop("monte_areia", rot=1, h=10)
def monte_areia(m, r):
    """Builder's sand pile with a few pebbles."""
    X, Y, Z = m.X - 8, m.Y - 8, m.Z
    rr = np.sqrt(X ** 2 + (Y * 1.05) ** 2)
    nz = fbm3(m.X, m.Y, m.Z, 0.25, 3, 71)
    hgt = 8.5 * np.clip(1 - (rr / 7.2) ** 1.6, 0, 1) + (nz - 0.5) * 1.6
    m.put((Z < hgt) & (rr < 7.6), (196, 184, 160), n=0.1)
    peb = (m.m > 0) & (ihash(np.floor(m.X), np.floor(m.Y), np.floor(m.Z), seed=72) > 0.96)
    m.put(peb, (140, 132, 118), n=0.1, paint=True)
    wet = (m.m > 0) & (Z < 1.5)
    m.put(wet, (160, 148, 124), n=0.08, paint=True)


@prop("conteiner_lixo", h=24)
def conteiner_lixo(m, r):
    """Green wheeled refuse container with a closed lid, a handle bar at the
    back and four castors, as in the sheets."""
    X, Y, Z = m.X, m.Y, m.Z
    grow = np.clip((Z - 3) / 16.0, 0, 1) * 0.8
    body = (Z > 3) & (Z < 19) & (X > 1.6 - grow) & (X < 14.4 + grow) & (Y > 2.6 - grow) & (Y < 13.4 + grow)
    m.put(body, GREEN_BIN, n=0.04)
    m.put(body & ((np.abs(X - 8) < 0.5) | (np.abs(Z - 11) < 0.4)) & (Y > 12), (40, 100, 48), n=0.03, paint=True)
    m.box(0.6, 1.6, 18.5, 15.4, 14.6, 20.5, (44, 108, 52), n=0.04)                # lid
    m.box(0.6, 13.6, 18, 15.4, 14.6, 19, (36, 90, 42), n=0.03)
    m.box(2, 0.6, 16, 14, 1.4, 17, (40, 44, 40), n=0.02)                          # handle bar
    for x in (2.5, 13.5):
        m.box(x - 0.5, 1, 14, x + 0.5, 2.5, 17, (40, 44, 40), n=0.02)
    for x, y in ((3.5, 4.5), (12.5, 4.5), (3.5, 11.5), (12.5, 11.5)):
        m.box(x - 1, y - 1, 2, x + 1, y + 1, 3.2, (60, 62, 60), n=0.02)
        m.cylx(y, 1.3, 1.3, x - 0.7, x + 0.7, BLACK, n=0.03)
    m.box(4, 13.4, 13, 8, 13.8, 15, (210, 210, 200), n=0, paint=True)             # number plate (blank)
    m.stain((90, 84, 60), 0.4, 0.3, 0.6, 0.8, seed=2)
    wear(m, 0.2, 8, 0.12)


@prop("varal", foot=(1, 2), h=36)
def varal(m, r):
    """Clothesline between two wooden posts with shirts, shorts and a towel
    pegged on it, as in the sheets."""
    for y in (1.5, 30.5):
        m.box(7, y - 1, 0, 9, y + 1, 33, POLE_WOOD, n=0.08, grain=2)
    m.seg((8, 1.5, 31), (8, 16, 29.5), 0.3, (200, 200, 196))
    m.seg((8, 16, 29.5), (8, 30.5, 31), 0.3, (200, 200, 196))
    rng = np.random.default_rng(93)
    y = 3.5
    k = 0
    while y < 27:
        col = CLOTHES[k % len(CLOTHES)]
        kind = ["shirt", "shorts", "towel", "shirt", "dress"][k % 5]
        sag = 30.2 - 1.4 * (1 - abs(y + 2.5 - 16) / 14.5)
        top = sag - 0.4
        if kind == "shirt":
            w = 5.0
            m.box(7.5, y, top - 9, 8.5, y + w, top, col, n=0.06)
            m.box(7.5, y - 1.2, top - 4, 8.5, y, top - 0.5, col, n=0.06)
            m.box(7.5, y + w, top - 4, 8.5, y + w + 1.2, top - 0.5, col, n=0.06)
            m.box(7.4, y + 1.8, top - 1.5, 8.6, y + 3.2, top, tuple(np.array(col) * 0.75), n=0, paint=True)
            y += w + 3
        elif kind == "shorts":
            w = 4.0
            m.box(7.5, y, top - 3, 8.5, y + w, top, col, n=0.06)
            m.box(7.5, y, top - 6, 8.5, y + 1.7, top - 3, col, n=0.06)
            m.box(7.5, y + w - 1.7, top - 6, 8.5, y + w, top - 3, col, n=0.06)
            y += w + 2.4
        elif kind == "towel":
            w = 4.5
            m.box(7.5, y, top - 11, 8.5, y + w, top, col, n=0.05)
            for zz in (top - 9, top - 7.5):
                m.box(7.4, y, zz, 8.6, y + w, zz + 0.6, WHITE, n=0, paint=True)
            y += w + 2
        else:
            w = 4.5
            m.box(7.5, y + 0.8, top - 5, 8.5, y + w - 0.8, top, col, n=0.06)
            m.box(7.5, y, top - 12, 8.5, y + w, top - 5, col, n=0.06)
            y += w + 2
        for py in (y - 2.5,):
            m.box(7.3, py, top - 0.5, 8.7, py + 0.6, top + 1.2, (200, 180, 60), n=0)   # peg
        k += 1
    wear(m, 0.12, 6, 0.06)


@prop("lona", foot=(2, 1), h=36)
def lona(m, r):
    """Blue plastic tarp stretched over four poles as a shade, sloping to the
    front, sagging between the poles, tied with rope."""
    for x in (1.5, 30.5):
        m.box(x - 0.8, 1, 0, x + 0.8, 2.6, 34, POLE_WOOD, n=0.08, grain=2)
        m.box(x - 0.8, 13.4, 0, x + 0.8, 15, 26, POLE_WOOD, n=0.08, grain=2)
    X, Y, Z = m.X, m.Y, m.Z
    t = np.clip((Y - 1) / 14.0, 0, 1)
    sag = 2.2 * np.sin(np.pi * np.clip((X - 1) / 30, 0, 1)) * np.sin(np.pi * np.clip(t, 0, 1) * 0.9 + 0.2)
    surf = 34.5 - t * 8.5 - sag
    sheet = (X > 0.5) & (X < 31.5) & (Y > 0.5) & (Y < 15.8) & (np.abs(Z - surf) < 0.6)
    m.put(sheet, (44, 96, 180), n=0.02)
    fold = sheet & (np.abs(np.sin(X * 0.45 + Y * 0.2)) > 0.93)
    m.put(fold, (36, 80, 156), n=0.01, paint=True)
    worn = sheet & (fbm3(m.X, m.Y, m.Z, 0.2, 3, 44) > 0.62)
    m.put(worn, (90, 130, 196), n=0.02, paint=True)
    edge = sheet & ((Y > 15.0) | (Y < 1.2) | (X < 1.2) | (X > 30.8))
    m.put(edge, (30, 66, 130), n=0.01, paint=True)
    for x in (1.5, 30.5):
        m.seg((x, 15, 25.5), (x + (2 if x < 16 else -2), 15.6, 0.5), 0.3, (190, 176, 130))
    m.stain((70, 80, 90), 0.4, 0.3, 0.6, 0.8, seed=4)
    wear(m, 0.12, 8, 0.06)


@prop("antena_parabolica", h=24)
def antena_parabolica(m, r):
    """Satellite dish on a short steel post with a concrete foot, tilted up
    towards the front, with its feed arm and LNB."""
    m.box(5, 3, 0, 11, 9, 2, CONC, n=0.06)
    m.cyl(8, 6, 0.9, 2, 13, STEEL_D, n=0.03)
    # dish: paraboloid around an axis tilted 40 degrees up towards +y
    c = np.array([8.0, 8.5, 15.0])
    a = np.radians(40)
    ax = np.array([0.0, np.cos(a), np.sin(a)])
    P = np.stack([m.X - c[0], m.Y - c[1], m.Z - c[2]], -1)
    along = P @ ax
    radial = np.sqrt(np.maximum((P ** 2).sum(-1) - along ** 2, 0))
    shell = (radial < 7.0) & (np.abs(along - radial ** 2 / 28.0) < 0.55)
    m.put(shell, (214, 214, 208), n=0.03)
    m.put(shell & (radial > 6.2), (180, 180, 174), n=0.02, paint=True)
    m.seg((8, 6, 13), tuple(c - ax * 0.4), 0.7, STEEL_D)
    f = c + ax * 7.0
    m.seg((8, 8.5 + 6.2 * np.sin(a) * 0.2, 15 - 6.2 * np.cos(a)), tuple(f), 0.4, STEEL_D)
    m.box(f[0] - 0.8, f[1] - 0.8, f[2] - 0.8, f[0] + 0.8, f[1] + 0.8, f[2] + 0.8, (80, 84, 88), n=0)
    m.stain((150, 140, 120), 0.4, 0.4, 0.64, 0.8, seed=3)
    wear(m, 0.12, 4, 0.08)


@prop("cavalete_obra", h=18)
def cavalete_obra(m, r):
    """Roadworks sawhorse: two splayed A-frame legs and two boards striped
    red and yellow on the front."""
    for x in (1.5, 14.5):
        m.seg((x, 4, 0.5), (x, 7.5, 15.5), 0.8, (170, 168, 160), n=0.04)
        m.seg((x, 12, 0.5), (x, 8.5, 15.5), 0.8, (170, 168, 160), n=0.04)
    for z0 in (5.5, 11.5):
        m.box(0, 8.8, z0, 16, 10, z0 + 3.2, WHITE, n=0.03)
        board = (m.m > 0) & (m.Y > 8.7) & (m.Y < 10.1) & (m.Z > z0) & (m.Z < z0 + 3.2)
        stripe = (np.floor((m.X - (m.Z - z0) * 1.2) / 2.5) % 2) == 0
        m.put(board & stripe, (214, 44, 36), n=0.03, paint=True)
        m.put(board & ~stripe, YELLOW, n=0.03, paint=True)
    wear(m, 0.2, 5, 0.1)


@prop("grade_contencao", h=18)
def grade_contencao(m, r):
    """Galvanised crowd-control barrier: tube frame, vertical bars and flat
    feet at both ends."""
    g = GALV
    m.seg((0.8, 8, 2.5), (0.8, 8, 16.2), 0.55, g, n=0.03)
    m.seg((15.2, 8, 2.5), (15.2, 8, 16.2), 0.55, g, n=0.03)
    m.seg((0.8, 8, 16.2), (15.2, 8, 16.2), 0.55, g, n=0.03)
    m.seg((0.8, 8, 3.5), (15.2, 8, 3.5), 0.55, g, n=0.03)
    x = 2.4
    while x < 14.5:
        m.box(x - 0.3, 7.6, 3.5, x + 0.3, 8.4, 16.2, (160, 166, 168), n=0.02)
        x += 1.6
    for xx in (0.8, 15.2):
        m.seg((xx, 2.5, 0.5), (xx, 13.5, 0.5), 0.5, g)
        m.seg((xx, 2.5, 0.5), (xx, 8, 2.8), 0.4, g)
        m.seg((xx, 13.5, 0.5), (xx, 8, 2.8), 0.4, g)
    wear(m, 0.15, 4, 0.06)


@prop("lixeira_aramada", rot=1, h=15)
def lixeira_aramada(m, r):
    """Wire-mesh street bin with a solid rim, half full."""
    X, Y, Z = m.X - 8, m.Y - 8, m.Z
    rr = np.sqrt(X ** 2 + Y ** 2)
    th = np.arctan2(Y, X)
    wall = (rr > 3.6) & (rr < 4.3) & (Z > 0.5) & (Z < 13)

    def mesh(X, Y, Z):
        # diamond wire lattice painted on the shell: light wire over dark navy (A_street_props)
        u = np.arctan2(Y - 8, X - 8) / (2 * np.pi) * 26
        wire = (np.mod(u + Z, 2.0) < 0.55) | (np.mod(u - Z, 2.0) < 0.55)
        return np.where(wire[:, None], np.array([[178, 186, 198]]), np.array([[46, 58, 82]]))
    m.put(wall, mesh, n=0.04)
    m.put((rr < 4.4) & (rr > 3.4) & (Z > 12.5) & (Z < 14), (190, 196, 206), n=0.03)
    m.put((rr < 4.3) & (Z < 1.2), (52, 66, 90), n=0.03)
    m.put((rr < 3.6) & (Z > 1) & (Z < 8 + 1.5 * np.sin(th * 3)), (120, 104, 80), n=0.25)
    m.ell(8.5, 7.5, 8.5, 2.6, 2.4, 1.6, (38, 38, 42), n=0.1)
    wear(m, 0.18, 4, 0.1)


@prop("lixeira_verde", rot=1, h=16)
def lixeira_verde(m, r):
    """Green plastic street bin, slightly tapered, with a dark rim."""
    X, Y, Z = m.X - 8, m.Y - 8, m.Z
    rr = np.sqrt(X ** 2 + Y ** 2)
    body = (Z > 0) & (Z < 13.5) & (rr < 3.6 + Z * 0.05)
    m.put(body, GREEN_BIN, n=0.04)
    m.put(body & (np.abs(Z - 11.5) < 0.5), (40, 100, 48), n=0.02, paint=True)
    m.put((rr < 4.5) & (rr > 3.2) & (Z > 13) & (Z < 14.5), (36, 90, 44), n=0.03)
    m.put((rr < 3.3) & (Z > 12.5) & (Z < 13.5), (30, 30, 34), n=0.1)
    m.stain((80, 90, 60), 0.4, 0.3, 0.6, 0.8, seed=5)
    wear(m, 0.2, 5, 0.12)


@prop("banco_concreto", rot=2, h=10)
def banco_concreto(m, r):
    """Precast concrete bench: a thick slab on two blocky legs."""
    m.box(2, 5, 0, 5, 11, 6, CONC_D, n=0.07)
    m.box(11, 5, 0, 14, 11, 6, CONC_D, n=0.07)
    m.box(0.5, 4, 6, 15.5, 12, 8.5, CONC_L, n=0.07)
    m.box(0.5, 4, 6, 15.5, 12, 6.8, CONC, n=0.05, paint=True)
    m.stain((110, 104, 92), 0.6, 0.35, 0.58, 0.78, seed=2)
    m.stain(MOSS, 0.4, 0.3, 0.6, 0.8, zmax=2)
    wear(m, 0.16, 4, 0.12)


@prop("floreira", rot=1, h=18)
def floreira(m, r):
    """Square concrete planter with a bushy green plant, a little chipped."""
    m.box(1, 2, 0, 15, 14, 8, CONC_L, n=0.08)
    m.cutbox(2.2, 3.2, 6, 13.8, 12.8, 8)
    m.box(2.2, 3.2, 5, 13.8, 12.8, 6.5, (70, 54, 40), n=0.15)
    rng = np.random.default_rng(97)
    for k in range(16):
        cx, cy = rng.uniform(3.5, 12.5), rng.uniform(4.5, 11.5)
        cz = rng.uniform(8, 13)
        col = (60, 112, 40) if k % 3 else (90, 140, 50)
        m.ell(cx, cy, cz, rng.uniform(1.5, 2.6), rng.uniform(1.5, 2.6), rng.uniform(1.2, 2.0), col, n=0.12)
    m.put((m.m > 0) & (m.Z > 7.5) & (ihash(np.floor(m.X * 2), np.floor(m.Y * 2), np.floor(m.Z * 2), seed=98) > 0.85),
          (120, 170, 70), n=0.05, paint=True)
    m.stain((110, 104, 92), 0.6, 0.35, 0.58, 0.78, seed=2, zmax=8)
    m.cutbox(14, 2, 6.5, 15, 4, 8)                                                 # chipped corner
    wear(m, 0.16, 4, 0.1)


@prop("tambor_transito", rot=1, h=17)
def tambor_transito(m, r):
    """Orange and white striped traffic drum on a black rubber base."""
    m.cyl(8, 8, 5.0, 0, 1.8, (30, 30, 32), n=0.04)
    for z0 in range(2, 15):
        rr = 4.0 + (0.25 if z0 in (5, 9, 13) else 0.0)
        col = WHITE if z0 in (6, 7, 10, 11) else ORANGE
        m.cyl(8, 8, rr, z0, z0 + 1, col, n=0.03)
    m.cyl(8, 8, 3.2, 15, 15.6, (210, 96, 26), n=0.03)
    m.box(7, 6, 15.5, 9, 10, 16.5, (40, 40, 42), n=0)
    wear(m, 0.18, 4, 0.12)


@prop("tampa_bueiro", rot=1, h=2)
def tampa_bueiro(m, r):
    """Round cast-iron manhole cover flush with the street (walkable)."""
    X, Y = m.X - 8, m.Y - 8
    rr = np.sqrt(X ** 2 + Y ** 2)
    m.put((rr < 5.6) & (m.Z < 0.5), (78, 78, 80), n=0.04)
    m.put((rr < 4.9) & (m.Z < 0.5), (60, 60, 62), n=0.05)
    pat = (rr < 4.4) & (m.Z < 0.5) & (((np.floor(X + 0.5) + np.floor(Y + 0.5)) % 2) == 0)
    m.put(pat, (86, 86, 86), n=0.05)
    m.put((np.abs(rr - 2.4) < 0.35) & (m.Z < 0.5), (90, 90, 92), n=0.03)
    m.put((rr < 1.0) & (m.Z < 0.5), (72, 72, 74), n=0.03)


@prop("grelha_bueiro", rot=2, h=2)
def grelha_bueiro(m, r):
    """Rectangular storm-drain grate with slots across (walkable)."""
    m.box(2, 5, 0, 14, 11, 0.5, (70, 70, 72), n=0.04)
    for x in range(3, 13, 2):
        m.box(x + 0.4, 6, 0, x + 1.4, 10, 0.5, (16, 16, 18), n=0)
    m.box(2, 5, 0, 14, 5.6, 0.5, (90, 88, 84), n=0.03)
    m.box(2, 10.4, 0, 14, 11, 0.5, (90, 88, 84), n=0.03)


@prop("orelhao", h=44)
def orelhao(m, r):
    """Brazilian public payphone: an orange egg-shaped fibreglass hood open
    at the front on a steel pole, the grey phone inside (no logo)."""
    m.box(6.5, 2, 0, 9.5, 5, 1, CONC, n=0.05)
    m.cyl(8, 3.5, 0.9, 1, 28, STEEL_D, n=0.03)
    X, Y, Z = m.X - 8, m.Y - 7.5, m.Z - 31
    outer = (X / 7.2) ** 2 + (Y / 6.8) ** 2 + (Z / 10.0) ** 2 <= 1
    inner = (X / 6.2) ** 2 + (Y / 5.8) ** 2 + (Z / 9.0) ** 2 <= 1
    shell = outer & ~inner
    opening = (Y > 0.5) & (Z < 4.5 + 0.0 * X)
    m.put(shell & ~opening, ORANGE, n=0.04)
    rim = shell & ~opening & (np.abs(Y - 0.5) < 0.9) & (Z < 4.5)
    m.put(rim, (250, 150, 50), n=0.02, paint=True)
    lip = outer & ~inner & opening & (Z < -7.5)
    m.cut(lip)
    m.box(5.5, 3, 24, 10.5, 5.2, 33, (150, 152, 150), n=0.03)                    # phone body
    m.box(6.2, 5.2, 28, 9.8, 5.6, 31.5, (60, 62, 64), n=0)                      # keypad
    for kx in (6.8, 8.0, 9.2):
        for kz in (28.6, 29.8, 31.0):
            m.box(kx - 0.3, 5.5, kz - 0.3, kx + 0.3, 5.8, kz + 0.3, (190, 190, 186), n=0)
    m.box(9.5, 5.0, 25.5, 10.8, 6.5, 32.5, (36, 36, 38), n=0.02)                # handset
    m.seg((10, 5.6, 25.5), (9, 6.6, 22), 0.3, (36, 36, 38))
    m.box(6.2, 5.2, 32, 9.8, 5.6, 33, (90, 140, 150), n=0)                      # small display
    m.stain((150, 90, 40), 0.35, 0.35, 0.62, 0.8, seed=4)
    wear(m, 0.15, 10, 0.08)


# ---- metro station ----------------------------------------------------------------------
@prop("catraca", h=20)
def catraca(m, r):
    """Station turnstile: a grey steel cabinet with a ticket slot and a
    green arrow light on the front, a three-arm rotor reaching across the
    passage on the +x side."""
    m.rbox(1.5, 2, 0, 6.5, 14, 15, (170, 174, 176), r=1.0, n=0.03)
    m.box(1.5, 2, 15, 6.5, 14, 16, (90, 96, 104), n=0.02)
    m.box(2.5, 13.8, 10.5, 5.5, 14.4, 13, (30, 34, 40), n=0)                     # display
    m.box(3.2, 14.3, 11.2, 4.8, 14.6, 12.3, (80, 230, 110), n=0, emit=True)       # arrow light
    m.box(2.8, 13.9, 8, 5.2, 14.4, 8.8, (40, 40, 44), n=0)                       # ticket slot
    m.box(3, 13.9, 3, 5, 14.3, 5, (230, 186, 40), n=0)                            # sticker
    hub = (8.0 - 1.5, 8.0, 11.0)
    m.cylx(8, 11, 1.2, 6.5, 7.8, STEEL_D, n=0.02)
    for a in (0, 2.094, 4.189):
        d = np.array([1.0, np.cos(a) * 0.75, np.sin(a) * 0.75])
        d = d / np.linalg.norm(d)
        p1 = np.array([7.6, 8.0, 11.0]) + np.array([7.0, np.cos(a) * 3.6, np.sin(a) * 3.6])
        m.seg((7.6, 8.0, 11.0), tuple(p1), 0.45, STEEL, n=0.02)
    m.box(14, 3, 0, 15.5, 13, 12, (150, 160, 168), n=0.02)                       # glass side panel
    m.box(14, 3, 11, 15.5, 13, 12, STEEL_D, n=0.02)
    wear(m, 0.12, 4, 0.05)


def two_post_sign(m, text, z0, z1, border=False, x0=1.5, x1=30.5, text_h=None, gap=txt.GAP):
    for x in (x0, x1):
        m.box(x - 0.9, 7.1, 0, x + 0.9, 8.9, z1 + 0.5, METRO_POST, n=0.03)
    m.box(x0, 7.4, z0, x1, 8.6, z1, METRO_BLUE, n=0.02)
    if border:
        bm = (m.m > 0) & (m.Y > 7.3) & (m.Y < 8.7) & (m.Z > z0) & (m.Z < z1) & (m.X > x0) & (m.X < x1) & \
            ((m.Z < z0 + 0.6) | (m.Z > z1 - 0.6) | (m.X < x0 + 0.6) | (m.X > x1 - 0.6))
        m.put(bm, WHITE, n=0.02, paint=True)
    th = text_h or (z1 - z0) * 0.5
    ztop = (z0 + z1) / 2.0 + th / 2.0
    sign_text(m, text, x0 + 2, x1 - 2, ztop, th, 8.0, 8.7, WHITE, gap=gap)
    sign_text(m, text, x0 + 2, x1 - 2, ztop, th, 7.3, 8.0, WHITE, mirror=True, gap=gap)


@prop("placa_metro", foot=(2, 1), h=48)
def placa_metro(m, r):
    """Blue station sign reading 'Metrô' on two dark steel posts, a lighter
    blue capping bar on top (as in the sheets)."""
    two_post_sign(m, "Metrô", 31, 44, text_h=7.5)
    m.box(1, 7, 44, 31, 9, 46, (60, 96, 196), n=0.02)
    m.stain((40, 40, 50), 0.25, 0.3, 0.64, 0.8, seed=3)
    wear(m, 0.12, 8, 0.05)


@prop("placa_estacao", foot=(2, 1), h=40)
def placa_estacao(m, r):
    """Blue 'ESTAÇÃO' sign with a white border on two posts."""
    two_post_sign(m, "ESTAÇÃO", 25, 39, border=True, x0=1.5, x1=30.5, text_h=5.6, gap=1.0)
    wear(m, 0.12, 8, 0.05)


@prop("cobertura_estacao", foot=(2, 1), h=50)
def cobertura_estacao(m, r):
    """Platform shelter: four blue-grey steel columns with knee braces under a
    curved roof of grey corrugated panels."""
    for x in (2.5, 29.5):
        for y in (3, 13):
            m.box(x - 1, y - 1, 0, x + 1, y + 1, 41, METRO_POST, n=0.03)
            m.box(x - 1.6, y - 1.6, 0, x + 1.6, y + 1.6, 1, (80, 88, 100), n=0.02)
        m.seg((x, 3, 34), (x, 7, 41), 0.5, METRO_POST)
        m.seg((x, 13, 34), (x, 9, 41), 0.5, METRO_POST)
    m.box(0.5, 2, 40.5, 31.5, 4, 42, METRO_POST, n=0.02)                        # eaves beams
    m.box(0.5, 12, 40.5, 31.5, 14, 42, METRO_POST, n=0.02)
    X, Y, Z = m.X, m.Y, m.Z
    curve = 42.2 + 3.2 * np.sin(np.pi * np.clip((Y - 0.3) / 15.4, 0, 1))
    roof = (X > 0.3) & (X < 31.7) & (Y > 0.3) & (Y < 15.7) & (Z > curve) & (Z < curve + 1.2)
    m.put(roof, (150, 154, 156), n=0.03)
    ribs = roof & ((np.floor(X / 1.0) % 2) == 0)
    m.put(ribs, (128, 132, 136), n=0.02, paint=True)
    seams = roof & ((X % 8.0) < 0.5)
    m.put(seams, (100, 104, 110), n=0.02, paint=True)
    m.stain((90, 94, 100), 0.3, 0.3, 0.6, 0.8, seed=3)
    wear(m, 0.12, 10, 0.06)


@prop("bilheteria", foot=(2, 1), h=46)
def bilheteria(m, r):
    """Ticket booth: grey metal panel walls, a glass front with a counter and
    a speaking grille, a blue sign band reading BILHETERIA, a door at the
    side."""
    m.box(1, 2, 0, 31, 15, 38, (170, 176, 180), n=0.03)
    m.box(0.5, 1.5, 38, 31.5, 15.5, 41, (120, 126, 132), n=0.02)
    m.cutbox(4, 13, 14, 28, 15.1, 32)
    m.box(4, 13, 14, 28, 14, 32, (40, 60, 70), n=0)                               # glass
    gl = (m.m > 0) & (m.Y > 12.9) & (m.Y < 14.1) & (m.Z > 14) & (m.Z < 32) & (m.X > 4) & (m.X < 28)
    refl = gl & (((m.X + m.Z * 0.7) % 9.0) < 1.2)
    m.put(refl, (140, 170, 176), n=0, paint=True)
    m.put(gl & (np.abs(m.X - 16) < 0.4), (120, 126, 132), n=0, paint=True)
    m.box(3.5, 13, 13, 28.5, 17, 14, (120, 126, 132), n=0.02)                     # counter
    m.box(9, 13.9, 19, 11, 14.2, 21, (90, 90, 92), n=0)                           # speaking grille
    m.box(21, 13.9, 19, 23, 14.2, 21, (90, 90, 92), n=0)
    m.box(7, 13.8, 14, 13, 14.2, 15, (20, 20, 22), n=0)                           # ticket tray
    m.box(19, 13.8, 14, 25, 14.2, 15, (20, 20, 22), n=0)
    m.box(1, 15, 33, 31, 15.6, 38, METRO_BLUE, n=0.02)                            # sign band
    sign_text(m, "BILHETERIA", 2.5, 29.5, 37.2, 3.4, 15.0, 15.7, WHITE, r=0.42, gap=1.0)
    m.box(30.9, 5, 0, 31.3, 12, 30, (140, 146, 150), n=0.02)                       # side door
    m.box(31.0, 10.5, 15, 31.4, 11.2, 16.5, (60, 60, 62), n=0)
    m.box(1, 15, 0, 31, 15.4, 3, (110, 114, 118), n=0.02)                         # kick plate
    wear(m, 0.14, 10, 0.06)


@prop("banco_estacao", foot=(2, 1), h=18)
def banco_estacao(m, r):
    """Station bench as drawn: orange wooden slats for the seat and the
    backrest on dark steel frames."""
    for x in (2, 16, 30):
        m.box(x - 0.6, 5, 0, x + 0.6, 6, 7, METRO_POST, n=0.02)
        m.box(x - 0.6, 11, 0, x + 0.6, 12, 7, METRO_POST, n=0.02)
        m.box(x - 0.6, 5, 6.5, x + 0.6, 12.5, 7.3, METRO_POST, n=0.02)
        m.box(x - 0.6, 11.5, 7, x + 0.6, 12.5, 16, METRO_POST, n=0.02)
    for y in (5.2, 7.4, 9.6):
        m.box(0.5, y, 7.3, 31.5, y + 1.8, 8.4, BENCH_WOOD, n=0.08, grain=0)
    for z in (10, 13):
        m.box(0.5, 11.2, z, 31.5, 12.2, z + 2.2, BENCH_WOOD, n=0.08, grain=0)
    m.stain((120, 70, 40), 0.35, 0.3, 0.6, 0.8, seed=2)
    wear(m, 0.15, 5, 0.06)


@prop("grade_plataforma", h=18)
def grade_plataforma(m, r):
    """Platform railing along the back edge of the tile: blue-grey posts, top
    and bottom rails and close vertical bars."""
    m.box(0, 1, 0, 1.4, 2.4, 17, METRO_POST, n=0.02)
    m.box(14.6, 1, 0, 16, 2.4, 17, METRO_POST, n=0.02)
    m.box(0, 1.2, 15.5, 16, 2.2, 16.8, METRO_POST, n=0.02)
    m.box(0, 1.2, 2, 16, 2.2, 3, METRO_POST, n=0.02)
    x = 2.2
    while x < 14.5:
        m.box(x - 0.3, 1.4, 3, x + 0.3, 2.0, 15.5, (120, 130, 146), n=0.02)
        x += 1.5
    wear(m, 0.12, 4, 0.05)


# ---- Carnaval -----------------------------------------------------------------------------
@prop("caixa_som", h=34)
def caixa_som(m, r):
    """Stack of black PA speaker cabinets: a big bass bin with two woofers
    and a top box with a woofer and a horn, metal corners and grilles."""
    def cabinet(x0, y0, z0, x1, y1, z1):
        m.box(x0, y0, z0, x1, y1, z1, (30, 30, 34), n=0.03)
        for cx in (x0, x1 - 0.8):
            for cz in (z0, z1 - 0.8):
                m.box(cx, y1 - 0.8, cz, cx + 0.8, y1, cz + 0.8, (150, 150, 150), n=0)
                m.box(cx, y0, cz, cx + 0.8, y0 + 0.8, cz + 0.8, (150, 150, 150), n=0)

    def woofer(cx, cz, rad, yf):
        X, Z = m.X - cx, m.Z - cz
        rr = np.sqrt(X ** 2 + Z ** 2)
        face = (m.Y > yf - 0.6) & (m.Y < yf) & (m.m > 0)
        m.put(face & (rr < rad), (70, 72, 78), n=0.04, paint=True)
        m.put(face & (rr < rad - 0.8), (46, 46, 52), n=0.06, paint=True)
        m.put(face & (rr < rad * 0.35), (110, 112, 118), n=0.02, paint=True)
        m.put(face & (np.abs(rr - rad) < 0.35), (150, 150, 156), n=0.02, paint=True)
    cabinet(1.5, 2, 0, 14.5, 14, 14)
    woofer(5, 7, 3.0, 14)
    woofer(11, 7, 3.0, 14)
    m.box(1.5, 13.6, 12.6, 14.5, 14, 13.2, (60, 60, 66), n=0, paint=True)
    cabinet(3, 3.5, 14, 13, 12.5, 31)
    woofer(8, 19.5, 3.4, 12.5)
    m.box(4.5, 12.0, 25, 11.5, 12.5, 29.5, (54, 54, 60), n=0.02)                   # horn
    m.box(6, 12.0, 26, 10, 12.6, 28.5, (24, 24, 26), n=0)
    m.box(3, 3.5, 31, 13, 12.5, 32, (60, 60, 66), n=0.02)
    m.box(6, 7, 32, 10, 9, 33, (150, 150, 150), n=0)                               # handle
    wear(m, 0.12, 6, 0.06)


@prop("mascara_gigante", h=66)
def mascara_gigante(m, r):
    """Giant Carnaval mask on a pole: a gold Colombina half-mask with
    upswept wing tips, a purple edge and big eye holes, a fan of purple,
    pink and gold plumes rising behind it (the mask of the trio's banner).
    In r0 the mask faces the camera diagonally (+x+y) so it reads frontal."""
    m.box(5, 5, 0, 11, 11, 2, (60, 40, 80), n=0.04)
    m.cyl(8, 8, 0.9, 2, 44, (196, 150, 60), n=0.04)
    s2 = np.sqrt(2.0)
    u = (m.X - m.Y) / s2                     # along the mask, screen-horizontal
    w = (m.X + m.Y - 16) / s2                # towards the camera
    # plumes behind the mask, fanned out in the mask's plane
    for k in range(11):
        a = np.radians(-70 + k * 14)
        col = [PURPLE, PINK, GOLD][k % 3]
        du, dz = np.sin(a) * 8.6, 8 + np.cos(a) * 9.5
        base = np.array([8.0, 8.0, 46.0]) + np.array([-0.7, -0.7, 0])
        tip = base + np.array([du / s2, -du / s2, dz])
        m.seg(tuple(base), tuple(tip), 1.0, col, r1=0.7, n=0.05)
        mid = base + (tip - base) * 0.6
        m.seg(tuple(mid), tuple(tip + np.array([0.6 * du / 8.6 / s2, -0.6 * du / 8.6 / s2, 1.0])), 1.6, col, r1=0.6, n=0.06)
    Z = m.Z - 45.0
    au = np.abs(u)
    top = 4.0 + 5.4 * np.clip((au - 2.4) / 7.0, 0, 1) ** 1.6
    bot = -4.4 + 2.0 * np.clip((au - 1.2) / 8.0, 0, 1) ** 1.2 - 0.8 * np.exp(-(u / 1.7) ** 2)
    curve = 2.6 - 0.035 * u ** 2
    plate = (au < 9.6) & (Z < top) & (Z > bot) & (np.abs(w - curve) < 0.9)
    eu, ez = 4.0, 0.8
    q = ((au - eu) / 2.8) ** 2 + ((Z - ez + 0.28 * (au - eu)) / 1.5) ** 2
    eyes = q < 1
    m.put(plate & ~eyes, GOLD, n=0.03)
    edge = plate & ~eyes & ((Z > top - 0.9) | (Z < bot + 0.9) | (au > 8.8))
    m.put(edge, PURPLE, n=0.02, paint=True)
    rim = plate & ~eyes & (q < 1.7)
    m.put(rim, (176, 96, 196), n=0.02, paint=True)
    gl = plate & ~eyes & ~edge & ~rim & (ihash(np.floor(m.X * 2), np.floor(m.Y * 2), np.floor(m.Z * 2), seed=92) > 0.93)
    m.put(gl, (255, 232, 150), n=0, paint=True)
    m.box(7.6, 7.6, 40, 9.6, 9.6, 45, (196, 150, 60), n=0.02)                        # bracket
    wear(m, 0.1, 6, 0.05)


@prop("faixa_carnaval", h=64)
def faixa_carnaval(m, r):
    """Carnaval pole: ribbons in the colours of the festa hanging from a
    star on top, a string of paper flags (bandeirinhas) running down to the
    front corner and a few coloured bulbs."""
    m.box(6.5, 6.5, 0, 9.5, 9.5, 1.5, CONC, n=0.05)
    m.cyl(8, 8, 0.8, 1.5, 58, (230, 226, 216), n=0.03)
    m.put(((m.X - 8) ** 2 + (m.Y - 8) ** 2 <= 0.9 ** 2) & (np.floor((m.Z - m.X * 0.3) / 3) % 2 == 0) & (m.Z < 58),
          (220, 50, 60), n=0.02, paint=True)
    # star on top
    X, Y, Z = m.X - 8, m.Y - 8, m.Z - 60
    th = np.arctan2(Z, X)
    rad = np.sqrt(X ** 2 + Z ** 2)
    star = (np.abs(Y) < 0.7) & (rad < 2.0 + 1.6 * (np.cos(th * 5) * 0.5 + 0.5))
    m.put(star, GOLD, n=0.03)
    rng = np.random.default_rng(95)
    for k in range(10):
        a = 2 * np.pi * k / 10 + rng.uniform(-0.2, 0.2)
        L = rng.uniform(5, 6.8)
        p0 = np.array([8.0, 8.0, 57.5])
        p1 = p0 + np.array([np.cos(a) * L * 0.55, np.sin(a) * L * 0.55, -3])
        p2 = p1 + np.array([np.cos(a) * L * 0.4, np.sin(a) * L * 0.4, -rng.uniform(14, 24)])
        col = CARNIVAL[k % len(CARNIVAL)]
        m.seg(tuple(p0), tuple(p1), 0.45, col, n=0.04)
        m.seg(tuple(p1), tuple(p2), 0.45, col, n=0.04)
    # bandeirinhas from the pole to the front-right corner
    a = np.array([8.0, 8.5, 50.0])
    b = np.array([15.0, 15.0, 14.0])
    for k in range(9):
        t = (k + 0.5) / 9.0
        p = a + (b - a) * t + np.array([0, 0, -3.0 * np.sin(np.pi * t)])
        col = CARNIVAL[(k * 3) % len(CARNIVAL)]
        tri = (np.abs(m.X - p[0]) + np.abs(m.Y - p[1]) < 1.8 - (p[2] - m.Z) * 0.6) & (m.Z <= p[2]) & (m.Z > p[2] - 3)
        m.put(tri, col, n=0.03)
    for k in range(18):
        t = k / 17.0
        p = a + (b - a) * t + np.array([0, 0, -3.0 * np.sin(np.pi * t)])
        m.box(p[0] - 0.3, p[1] - 0.3, p[2] - 0.2, p[0] + 0.3, p[1] + 0.3, p[2] + 0.3, (210, 200, 180), n=0)
    for k, z in enumerate((30, 36, 42)):
        m.ell(8, 9.2, z, 0.9, 0.9, 1.1, CARNIVAL[k + 2], n=0, emit=True)
    wear(m, 0.1, 4, 0.05)
