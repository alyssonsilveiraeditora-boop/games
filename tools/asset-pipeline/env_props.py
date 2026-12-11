"""Prop voxel models (asset contract section 2.4).

Each model is built in rotation r0 (front faces world +y) inside its
footprint: x in [0, 16*fx), y in [0, 16*fy) voxels, z up from the floor.
Rotations r1..r3 rotate the voxel grid; the renderer is shared with walls.
"""
import numpy as np

from env_kit import R, Model, fbm3, ihash, render, rot90, smooth, trim

# ---- palette shortcuts (base colours before shading) -----------------------------
WD, WM, WL, WG = (70, 49, 35), (102, 73, 50), (136, 103, 70), (112, 103, 90)
WH, CR = (180, 176, 162), (166, 156, 130)
ST, SD, CH, BK = (116, 120, 122), (64, 68, 72), (150, 154, 152), (36, 34, 34)
RU = (116, 64, 38)
FR, FB, FG, FL, FBE, FGY = (112, 50, 44), (60, 74, 96), (76, 86, 58), (92, 62, 44), (146, 130, 102), (94, 94, 92)
GL, GH = (46, 64, 70), (136, 158, 158)
LF, LD, LL = (60, 80, 42), (38, 54, 30), (92, 106, 58)
CON, PAPER = (124, 120, 114), (172, 166, 142)
GOODS = [(130, 54, 44), (60, 80, 104), (150, 128, 66), (82, 96, 60), (160, 150, 124), (112, 72, 46),
         (68, 104, 98), (140, 90, 50), (90, 70, 90), (170, 160, 140), (120, 40, 40), (60, 60, 64)]
BOOKS = [(96, 40, 36), (52, 66, 88), (70, 84, 56), (120, 100, 62), (64, 52, 44), (130, 120, 100),
         (84, 46, 62), (40, 48, 52)]

PROPS = {}


def prop(name, rot=4, foot=(1, 1), h=32, pad=0):
    def deco(fn):
        PROPS[name] = (fn, rot, foot, h, pad)
        return fn
    return deco


def mul(m, mask, f):
    mask = mask & (m.m > 0)
    m.c[mask] = m.c[mask] * f


def B(m, x0, y0, z0, x1, y1, z1):
    return m.boxmask(x0, y0, z0, x1, y1, z1)


def legs(m, x0, y0, x1, y1, z1, col, t=1, z0=0, **kw):
    for lx, ly in ((x0, y0), (x1 - t, y0), (x0, y1 - t), (x1 - t, y1 - t)):
        m.box(lx, ly, z0, lx + t, ly + t, z1, col, **kw)


def seam_x(m, x, y, z0, z1, f=0.55):
    mul(m, B(m, x, y, z0, x + 1, y + 1, z1), f)


def seam_z(m, z, y, x0, x1, f=0.55):
    mul(m, B(m, x0, y, z, x1, y + 1, z + 1), f)


def goods(m, x0, x1, y0, y1, z, hmax, rng, fill=0.75, pal=GOODS):
    x = x0
    while x < x1:
        w = int(rng.integers(1, 4))
        w = min(w, x1 - x)
        if rng.random() < fill:
            kind = rng.integers(3)
            col = np.array(pal[rng.integers(len(pal))]) * (0.85 + 0.3 * rng.random())
            d = int(rng.integers(2, max(3, y1 - y0 + 1)))
            if kind == 0 and w >= 1:      # bottle
                h = int(rng.integers(3, hmax + 1))
                m.box(x, y1 - 2, z, x + 1, y1, z + h, tuple(col), n=0.06)
                m.box(x, y1 - 1, z + h, x + 1, y1, z + h + 1, (60, 60, 60), n=0)
                w = 1
            elif kind == 1:               # can / jar with a silver lid
                h = int(rng.integers(2, max(3, hmax - 1)))
                m.box(x, y1 - d, z, x + w, y1, z + h, tuple(col), n=0.06)
                m.box(x, y1 - d, z + h - 1, x + w, y1, z + h, (150, 150, 146), n=0.05, paint=True)
            else:                         # box with a label band
                h = int(rng.integers(2, hmax + 1))
                m.box(x, y1 - d, z, x + w, y1, z + h, tuple(col), n=0.06)
                if h >= 3:
                    m.box(x, y1 - 1, z + 1, x + w, y1, z + 2, tuple(np.minimum(col * 1.35 + 20, 230)), n=0.05, paint=True)
        x += w + (1 if rng.random() < 0.25 else 0)
    # a knocked-over item lying on its side
    if rng.random() < 0.6 and x1 - x0 > 5:
        lx = int(rng.integers(x0, x1 - 4))
        col = pal[rng.integers(len(pal))]
        m.box(lx, y1 - 2, z, lx + 4, y1, z + 1, col, n=0.06)


def books(m, x0, x1, y0, y1, z, hmax, rng, fill=0.85):
    x = x0
    while x < x1:
        if rng.random() < fill:
            h = int(rng.integers(max(2, hmax - 3), hmax + 1))
            col = BOOKS[rng.integers(len(BOOKS))]
            d = int(rng.integers(max(2, y1 - y0 - 2), y1 - y0 + 1))
            m.box(x, y1 - d, z, x + 1, y1, z + h, col, n=0.08)
            if rng.random() < 0.3:
                m.box(x, y1 - 1, z + h - 2, x + 1, y1, z + h - 1, (150, 136, 90), n=0, paint=True)
            x += 1
        else:
            if rng.random() < 0.4 and x + 4 <= x1:   # a book lying flat
                m.box(x, y1 - 4, z, x + 4, y1, z + 1, BOOKS[rng.integers(len(BOOKS))], n=0.06)
                x += 4
            else:
                x += 1


def cushion(m, x0, y0, z0, x1, y1, z1, col, **kw):
    m.rbox(x0, y0, z0, x1, y1, z1, col, r=1.5, top=True, n=0.05, **kw)
    m.put(B(m, x0, y0, z1 - 1, x1, y1, z1) & (m.rng.random(m.shape) > 0.6), col, n=0.12, paint=True)


def wear(m, a=0.22, h=8, blotch=0.14):
    m.grime(a, h, blotch)


# ======================================================================================
# residential
# ======================================================================================
@prop("fridge", h=32)
def fridge(m, r):
    m.rbox(1, 3, 0, 15, 15, 29, WH, r=1.0, top=True, n=0.03)
    seam_z(m, 19, 14, 1, 15, 0.5)
    m.box(12, 15, 8, 13, 16, 17, CH, n=0.05)
    m.box(12, 15, 21, 13, 16, 27, CH, n=0.05)
    m.box(2, 14, 0, 14, 15, 1, (40, 40, 40), n=0)       # vent grille
    m.box(4, 15, 22, 7, 16, 26, PAPER, n=0.05)            # note on the freezer door
    m.box(8, 15, 12, 10, 16, 15, (150, 120, 70), n=0.05)   # photo
    m.box(5, 15, 10, 6, 16, 11, (120, 40, 36), n=0)        # magnet
    m.box(3, 5, 29, 11, 12, 33, (148, 122, 86), n=0.08)    # cardboard box on top
    m.box(3, 8, 32, 11, 9, 33, (176, 162, 120), n=0, paint=True)
    m.stain(RU, 0.6, 0.35, 0.66, 0.8, zmax=6, seed=4)
    wear(m, 0.25, 10, 0.18)


@prop("stove", h=24)
def stove(m, r):
    m.box(1, 3, 0, 15, 15, 14, WH, n=0.03)
    m.box(1, 3, 14, 15, 15, 15, (150, 148, 140), n=0.03)
    for bx, by in ((3, 6), (9, 6), (3, 11), (9, 11)):
        m.box(bx, by, 14, bx + 4, by + 3, 15, (40, 40, 40), n=0.05)
        m.box(bx + 1, by + 1, 14, bx + 3, by + 2, 15, (90, 88, 84), n=0.05)
    m.box(1, 3, 15, 15, 5, 19, WH, n=0.03)
    for kx in (3, 6, 9, 12):
        m.box(kx, 5, 17, kx + 1, 6, 18, BK, n=0)
    m.box(3, 14, 3, 13, 15, 11, (40, 44, 46), n=0.05)       # oven window
    m.box(4, 14, 9, 7, 15, 10, (90, 104, 106), n=0, paint=True)
    m.box(3, 15, 12, 13, 16, 13, CH, n=0.04)                 # handle bar
    m.cyl(5, 7.5, 2.6, 15, 19, (70, 72, 74), n=0.05)         # pot
    m.cyl(5, 7.5, 1.6, 18, 19.5, (34, 30, 28), n=0.05)
    m.stain((40, 30, 24), 0.7, 0.4, 0.66, 0.78, seed=2)
    wear(m, 0.25, 8, 0.18)


@prop("kitchen_counter", h=24)
def kitchen_counter(m, r):
    m.box(0, 4, 1, 16, 15, 14, (128, 98, 66), n=0.05, grain=2)
    m.box(1, 4, 0, 15, 14, 1, (40, 34, 30), n=0)
    seam_x(m, 7, 14, 1, 14)
    seam_x(m, 8, 14, 1, 14, 0.75)
    for hx in (5, 10):
        m.box(hx, 15, 9, hx + 1, 16, 12, CH, n=0.05)
    m.box(0, 3, 14, 16, 16, 15, (150, 144, 128), n=0.04)
    m.box(0, 3, 15, 16, 5, 17, (150, 144, 128), n=0.04)      # backsplash lip
    m.box(2, 7, 15, 8, 12, 16, (120, 86, 54), n=0.06, grain=0)  # cutting board
    m.cyl(12, 7, 1.6, 15, 19, (150, 146, 120), n=0.05)          # jar
    m.box(11, 6, 19, 13, 8, 20, (90, 60, 40), n=0)
    wear(m)


@prop("kitchen_sink", h=24)
def kitchen_sink(m, r):
    kitchen_counter(m, r)
    m.cutbox(0, 3, 15, 16, 16, 17)
    m.cutbox(2, 5, 15, 16, 16, 24)
    m.box(0, 3, 15, 16, 5, 17, (150, 144, 128), n=0.04)
    m.box(2, 6, 10, 14, 14, 15, (140, 144, 144), n=0.04)
    m.cutbox(3, 7, 11, 13, 13, 15)
    m.box(4, 8, 11, 8, 11, 12, (120, 116, 100), n=0.1)       # dirty dishes
    m.box(8, 9, 11, 11, 12, 13, (160, 150, 120), n=0.06)
    m.box(7, 4, 15, 9, 6, 20, CH, n=0.04)
    m.box(7, 6, 19, 9, 9, 20, CH, n=0.04)
    m.stain((90, 70, 40), 0.6, 0.4, 0.6, 0.75, seed=7)


@prop("cupboard", h=40)
def cupboard(m, r):
    m.box(1, 5, 1, 15, 15, 34, (118, 88, 58), n=0.05, grain=2)
    m.box(2, 5, 0, 14, 14, 1, (40, 34, 30), n=0)
    m.box(0, 4, 34, 16, 16, 35, (98, 72, 48), n=0.05)
    seam_x(m, 8, 14, 1, 34)
    seam_z(m, 22, 14, 1, 15)
    for z0, z1 in ((2, 21), (23, 33)):
        for x0, x1 in ((2, 7), (9, 14)):
            mul(m, B(m, x0, 14, z0, x1, 15, z0 + 1) | B(m, x0, 14, z1 - 1, x1, 15, z1) | B(m, x0, 14, z0, x0 + 1, 15, z1) | B(m, x1 - 1, 14, z0, x1, 15, z1), 0.82)
    for hx in (6, 10):
        m.box(hx, 15, 18, hx + 1, 16, 21, CH, n=0.04)
    m.box(3, 7, 35, 9, 12, 38, (140, 120, 80), n=0.08)
    wear(m, 0.25, 10)


@prop("table_wood", rot=1, h=24)
def table_wood(m, r):
    m.box(1, 1, 11, 15, 15, 13, (110, 78, 52), n=0.06, grain=0)
    legs(m, 2, 2, 14, 14, 11, (88, 62, 42), t=2, n=0.05)
    m.box(2, 3, 10, 14, 13, 11, (88, 62, 42), n=0.05)
    m.cyl(5, 6, 1.4, 13, 16, (170, 164, 148), n=0.05)        # mug
    m.ell(10, 9, 13.3, 3, 3, 0.6, (176, 172, 160), n=0.04)   # plate
    m.box(4, 10, 13, 8, 13, 14, PAPER, n=0.06)
    m.box(9, 11, 0, 12, 13, 1, (150, 146, 136), n=0.05)      # fallen paper
    wear(m, 0.2, 6)


@prop("chair", h=24)
def chair(m, r):
    c = (108, 78, 52)
    m.box(3, 3, 7, 13, 13, 8, c, n=0.06, grain=0)
    legs(m, 3, 3, 13, 13, 7, (90, 64, 44), n=0.05)
    m.box(3, 3, 8, 4, 4, 18, (90, 64, 44), n=0.05)
    m.box(12, 3, 8, 13, 4, 18, (90, 64, 44), n=0.05)
    m.box(3, 3, 16, 13, 4, 18, c, n=0.06)
    for sx in (5, 8, 10):
        m.box(sx, 3, 9, sx + 1, 4, 16, c, n=0.06)
    m.box(4, 4, 8, 12, 12, 9, (110, 56, 46), n=0.08)          # thin seat pad
    wear(m, 0.2, 6)


def upholstered(m, x1, col, seed_r):
    """Sofa/armchair body along x in [1, x1-1); front +y."""
    foot = (60, 44, 32)
    for fx in (2, x1 - 3):
        for fy in (3, 13):
            m.box(fx, fy, 0, fx + 1, fy + 1, 2, foot, n=0)
    m.rbox(1, 2, 2, x1 - 1, 15, 7, col, r=1.0, top=False, n=0.06)
    m.rbox(1, 2, 7, x1 - 1, 6, 16, col, r=1.5, top=True, n=0.06)       # back
    m.rbox(1, 2, 7, 4, 15, 12, tuple(np.array(col) * 0.95), r=1.5, n=0.06)   # arms
    m.rbox(x1 - 4, 2, 7, x1 - 1, 15, 12, tuple(np.array(col) * 0.95), r=1.5, n=0.06)
    n = max(1, (x1 - 8) // 10)
    w = (x1 - 8) / n
    for i in range(n):
        a = 4 + i * w
        cushion(m, a, 5, 7, a + w, 15, 9, tuple(np.array(col) * (1.04 if i % 2 else 1.0)))
        cushion(m, a + 0.5, 5, 9, a + w - 0.5, 7, 14, tuple(np.array(col) * 1.02))
    rng = np.random.default_rng(seed_r)
    # torn cushion with exposed foam + a stain
    tx = 5 + rng.integers(0, max(1, x1 - 12))
    m.box(tx, 9, 8, tx + 3, 12, 9, (168, 150, 96), n=0.1, paint=True)
    m.stain((50, 40, 30), 0.5, 0.35, 0.66, 0.8, seed=seed_r)


@prop("sofa", foot=(2, 1), h=24)
def sofa(m, r):
    upholstered(m, 32, (82, 92, 62), 3)
    m.box(22, 11, 9, 28, 14, 10, (120, 60, 50), n=0.08)       # dropped blanket
    m.box(23, 14, 4, 27, 15, 9, (120, 60, 50), n=0.08)
    wear(m, 0.22, 8)


@prop("armchair", h=24)
def armchair(m, r):
    upholstered(m, 16, (110, 72, 52), 5)
    wear(m, 0.22, 8)


def bed(m, w, L, blanket, pillows):
    frame = (96, 68, 46)
    m.box(1, 1, 2, w - 1, L - 1, 5, frame, n=0.06, grain=1)
    legs(m, 1, 1, w - 1, L - 1, 2, (70, 50, 36), t=2, n=0.05)
    m.box(1, 1, 5, w - 1, 3, 16, frame, n=0.06, grain=0)        # headboard (back)
    m.box(1, 1, 16, w - 1, 3, 17, (80, 56, 38), n=0.05)
    m.box(1, L - 2, 5, w - 1, L - 1, 9, frame, n=0.06)          # footboard
    m.rbox(2, 3, 5, w - 2, L - 2, 8, (170, 164, 146), r=1, n=0.04)
    for px0, px1 in pillows:
        m.rbox(px0, 3, 8, px1, 7, 10, (172, 170, 160), r=1.2, n=0.05)
    # rumpled blanket with drape over the sides
    m.box(2, 9, 8, w - 2, L - 2, 9, blanket, n=0.06)
    m.put(B(m, 2, 9, 9, w - 2, L - 2, 10) & (fbm3(m.X, m.Y, m.Z, 0.25, 2, 9) > 0.55), blanket, n=0.08)
    m.box(1, 9, 4, 2, L - 3, 8, blanket, n=0.06)
    m.box(w - 2, 9, 4, w - 1, L - 3, 8, blanket, n=0.06)
    m.box(w - 1, 12, 3, w, L - 6, 7, blanket, n=0.06) if w < 32 else None
    m.stain((120, 104, 70), 0.5, 0.3, 0.66, 0.78, seed=6)


@prop("bed_single", foot=(1, 2), h=24)
def bed_single(m, r):
    bed(m, 16, 32, (70, 84, 104), [(3, 13)])
    wear(m, 0.2, 6)


@prop("bed_double", foot=(2, 2), h=24)
def bed_double(m, r):
    bed(m, 32, 32, (118, 62, 50), [(3, 15), (17, 29)])
    m.stain((90, 20, 20), 0.6, 0.3, 0.72, 0.8, seed=11)
    wear(m, 0.2, 6)


@prop("wardrobe", h=40)
def wardrobe(m, r):
    c = (86, 60, 40)
    m.box(1, 6, 1, 15, 15, 33, c, n=0.05, grain=2)
    m.box(1, 6, 0, 2, 7, 1, BK, n=0)
    m.box(14, 14, 0, 15, 15, 1, BK, n=0)
    m.box(1, 14, 0, 2, 15, 1, BK, n=0)
    m.box(0, 5, 33, 16, 16, 35, (74, 52, 36), n=0.05)
    seam_x(m, 8, 14, 1, 33)
    for x0, x1 in ((2, 7), (9, 14)):
        mul(m, B(m, x0, 14, 3, x1, 15, 31) & ~B(m, x0 + 1, 14, 4, x1 - 1, 15, 30), 0.78)
    for hx in (7, 9):
        m.box(hx, 15, 16, hx + 1, 16, 19, (150, 126, 70), n=0)
    m.box(3, 8, 35, 12, 13, 39, (70, 56, 46), n=0.08)            # suitcase on top
    m.box(6, 10, 39, 9, 11, 40, BK, n=0)
    wear(m, 0.22, 10)


@prop("dresser", h=28)
def dresser(m, r):
    c = (112, 82, 56)
    m.box(1, 6, 1, 15, 15, 13, c, n=0.05, grain=0)
    legs(m, 1, 6, 15, 15, 1, (60, 44, 32))
    m.box(0, 5, 13, 16, 16, 14, (96, 70, 48), n=0.05)
    for z in (5, 9):
        seam_z(m, z, 14, 1, 15)
    seam_x(m, 8, 14, 1, 13)
    for z in (3, 7, 11):
        for hx in (4, 11):
            m.box(hx, 15, z, hx + 1, 16, z + 1, (150, 126, 70), n=0)
    m.box(3, 6, 14, 13, 7, 26, (80, 58, 40), n=0.05)              # mirror frame
    m.box(4, 7, 15, 12, 8, 25, (80, 58, 40), n=0.05)
    mul(m, B(m, 4, 7, 15, 12, 8, 25), 1.0)
    m.box(4, 7, 15, 12, 8, 25, (70, 90, 94), n=0.05)
    m.box(5, 7, 21, 7, 8, 24, (130, 150, 150), n=0, paint=True)
    m.box(10, 10, 14, 12, 12, 16, (130, 110, 140), n=0.05)        # perfume bottle
    m.box(3, 11, 14, 7, 14, 15, (150, 130, 90), n=0.08)
    wear(m)


@prop("nightstand", h=24)
def nightstand(m, r):
    c = (112, 82, 56)
    m.box(4, 6, 1, 12, 14, 9, c, n=0.05)
    legs(m, 4, 6, 12, 14, 1, (60, 44, 32))
    seam_z(m, 5, 13, 4, 12)
    m.box(7, 14, 6, 9, 15, 7, (150, 126, 70), n=0)
    m.cyl(8, 9, 1.4, 9, 12, (150, 140, 110), n=0.05)              # lamp base
    m.cyl(8, 9, 0.6, 12, 15, (60, 58, 54), n=0)
    m.cyl(8, 9, 3.2, 15, 19, (176, 160, 120), n=0.05)
    m.cyl(8, 9, 2.0, 15, 16, (120, 104, 80), n=0)
    wear(m)


@prop("bookshelf", h=36)
def bookshelf(m, r):
    rng = np.random.default_rng(31 + r)
    c = (96, 68, 46)
    m.box(1, 9, 0, 2, 15, 32, c, n=0.05, grain=2)
    m.box(14, 9, 0, 15, 15, 32, c, n=0.05, grain=2)
    m.box(1, 9, 0, 15, 10, 32, tuple(np.array(c) * 0.8), n=0.05)
    for z in (0, 8, 16, 24, 31):
        m.box(1, 9, z, 15, 15, z + 1, c, n=0.05, grain=0)
    for z in (1, 9, 17, 25):
        books(m, 2, 14, 10, 15, z, 6, rng)
    wear(m, 0.22, 10)


@prop("tv_stand", h=28)
def tv_stand(m, r):
    c = (70, 54, 42)
    m.box(1, 7, 0, 15, 14, 7, c, n=0.05)
    m.cutbox(2, 9, 1, 14, 14, 6)
    m.box(3, 9, 1, 8, 13, 3, (40, 40, 44), n=0.05)                 # VCR
    m.box(9, 10, 1, 13, 13, 4, (130, 110, 80), n=0.08)              # tapes
    m.rbox(3, 7, 7, 13, 13, 17, (54, 52, 50), r=1, n=0.04)          # CRT
    m.box(4, 8, 6.5, 12, 11, 8, (54, 52, 50), n=0)
    m.box(4, 12, 9, 12, 13, 16, (34, 42, 44), n=0.03)
    m.box(5, 12, 13, 7, 13, 15, (100, 116, 116), n=0, paint=True)
    m.seg((6, 9, 17), (3, 8, 24), 0.5, (120, 120, 118))
    m.seg((10, 9, 17), (13, 9, 23), 0.5, (120, 120, 118))
    wear(m)


@prop("desk", h=28)
def desk(m, r):
    c = (118, 88, 60)
    m.box(0, 5, 11, 16, 15, 12, c, n=0.05, grain=0)
    m.box(11, 5, 0, 16, 15, 11, c, n=0.05)
    for z in (4, 8):
        seam_z(m, z, 14, 11, 16)
    for z in (2, 6, 9):
        m.box(13, 15, z, 14, 16, z + 1, CH, n=0)
    legs(m, 0, 5, 2, 15, 11, (90, 66, 46), t=1)
    m.box(0, 5, 0, 11, 6, 11, tuple(np.array(c) * 0.85), n=0.05)   # modesty panel
    m.cyl(3, 8, 1.5, 12, 13, (60, 60, 58), n=0)                      # desk lamp
    m.seg((3, 8, 13), (5, 9, 19), 0.5, (60, 60, 58))
    m.seg((5, 9, 19), (7, 11, 17), 0.9, (90, 100, 80))
    m.box(8, 8, 12, 12, 13, 13, PAPER, n=0.06)
    m.box(12, 7, 12, 15, 11, 14, (96, 40, 36), n=0.06)
    wear(m)


@prop("toilet", h=24)
def toilet(m, r):
    m.ell(8, 10.5, 3, 4, 4.5, 4.5, WH, n=0.03)
    m.cutbox(0, 0, -5, 16, 16, 0)
    m.box(6, 7, 0, 10, 12, 4, WH, n=0.03)
    m.ell(8, 10.5, 6, 4.2, 4.6, 1.2, (186, 182, 170), n=0.03)
    m.box(4, 3, 6, 12, 7, 14, WH, n=0.03)
    m.box(4, 3, 14, 12, 7, 15, (190, 186, 174), n=0.03)
    m.box(10, 6, 12, 11, 7, 13, CH, n=0)
    m.stain((110, 84, 40), 0.6, 0.4, 0.62, 0.75, seed=3)
    wear(m, 0.3, 6, 0.18)


@prop("bathtub", foot=(1, 2), h=20)
def bathtub(m, r):
    m.rbox(1, 1, 0, 15, 31, 9, WH, r=1.5, top=False, n=0.03)
    m.cutbox(3, 3, 3, 13, 29, 10)
    m.box(3, 3, 3, 13, 29, 4, (90, 96, 84), n=0.08)                # scummy water
    m.box(7, 2, 9, 9, 4, 12, CH, n=0.03)
    m.box(7, 4, 11, 9, 5, 12, CH, n=0.03)
    m.box(7, 3, 4, 9, 6, 9, (120, 80, 44), n=0.1, paint=True)      # rust streak
    m.box(1, 1, 0, 15, 31, 1, (150, 146, 136), n=0.03, paint=True)
    m.stain((120, 100, 70), 0.5, 0.35, 0.6, 0.75, seed=2)
    wear(m, 0.25, 6)


@prop("bathroom_sink", h=24)
def bathroom_sink(m, r):
    m.box(7, 8, 0, 10, 11, 10, WH, n=0.03)
    m.rbox(3, 5, 10, 13, 14, 13, WH, r=1.5, top=False, n=0.03)
    m.cutbox(4.5, 7, 11, 11.5, 12.5, 14)
    m.box(7, 5, 13, 9, 7, 16, CH, n=0.03)
    m.box(7, 7, 15, 9, 8, 16, CH, n=0.03)
    m.box(4, 5, 13, 6, 6, 14, (150, 140, 110), n=0)                 # soap
    m.stain((110, 90, 50), 0.6, 0.4, 0.62, 0.78, seed=8)
    wear(m, 0.25, 6)


@prop("washing_machine", h=24)
def washing_machine(m, r):
    m.rbox(1, 2, 0, 15, 15, 14, WH, r=0.8, top=True, n=0.03)
    m.box(1, 2, 11, 15, 5, 14, (160, 158, 150), n=0.03, paint=True)
    m.box(1, 2, 14, 15, 5, 16, (170, 168, 160), n=0.03)
    for kx in (3, 11):
        m.box(kx, 5, 14, kx + 2, 6, 15, (70, 70, 70), n=0)
    m.box(6, 5, 14, 9, 6, 15, (40, 60, 56), n=0)
    X, Z = m.X - 8, m.Z - 6.5
    ring = (X ** 2 + Z ** 2 <= 20) & (m.Y > 14) & (m.Y < 16)
    m.put(ring, CH, n=0.04)
    glass = (X ** 2 + Z ** 2 <= 9) & (m.Y > 14) & (m.Y < 16)
    m.put(glass, (54, 66, 70), n=0.04)
    m.put(glass & (Z > 0.8) & (X < 0), (110, 126, 126), n=0)
    m.put(glass & (Z < -1.2), (110, 96, 80), n=0.08)                 # clothes inside
    m.stain(RU, 0.6, 0.4, 0.62, 0.78, zmax=5, seed=2)
    wear(m, 0.25, 8)


@prop("coat_rack", rot=1, h=36)
def coat_rack(m, r):
    c = (80, 58, 40)
    m.cyl(8, 8, 0.8, 0, 30, c, n=0.05)
    for dx, dy in ((4, 0), (-4, 0), (0, 4), (0, -4)):
        m.seg((8, 8, 1.5), (8 + dx, 8 + dy, 0.5), 0.6, c)
    for dx, dy in ((2, 0), (-2, 0), (0, 2), (0, -2)):
        m.seg((8, 8, 27), (8 + dx, 8 + dy, 29), 0.5, c)
    m.ell(9.5, 8, 21, 2.4, 3.2, 6, (54, 58, 52), n=0.08)             # coat
    m.ell(9.5, 8, 15.5, 2.8, 3.5, 1.5, (54, 58, 52), n=0.08)
    m.cyl(6.5, 7.5, 2.4, 28.5, 29.5, (74, 60, 48), n=0.05)           # hat
    m.cyl(6.5, 7.5, 1.4, 29, 31, (74, 60, 48), n=0.05)
    wear(m, 0.2, 6)


@prop("plant_pot", rot=1, h=24)
def plant_pot(m, r):
    rng = np.random.default_rng(5)
    m.cyl(8, 8, 4.2, 0, 6, (112, 64, 44), n=0.05)
    m.cyl(8, 8, 4.6, 5, 6.5, (122, 70, 48), n=0.05)
    m.cyl(8, 8, 3.6, 5, 6.5, (50, 38, 28), n=0.08)
    for i in range(9):
        a = rng.uniform(0, 2 * np.pi)
        L = rng.uniform(5, 10)
        tip = (8 + np.cos(a) * L * 0.6, 8 + np.sin(a) * L * 0.6, 6 + L * 0.9 - rng.uniform(0, 3))
        col = (LF, (96, 92, 50), (110, 84, 50))[rng.integers(3)]
        m.seg((8, 8, 6), tip, 0.7, col, n=0.08)
        m.ell(tip[0], tip[1], tip[2], 1.4, 1.4, 0.8, col, n=0.1)
    wear(m, 0.2, 5)


@prop("lamp_floor", rot=1, h=36)
def lamp_floor(m, r):
    m.cyl(8, 8, 2.6, 0, 1, (50, 48, 46), n=0.03)
    m.cyl(8, 8, 0.6, 1, 26, (60, 58, 54), n=0.03)
    for z in range(24, 31):
        rr = 3 + (30 - z) * 0.4
        m.cyl(8, 8, rr, z, z + 1, (170, 150, 112), n=0.04)
    m.cyl(8, 8, 2.4, 23.5, 27, (110, 92, 66), n=0)
    m.stain((120, 100, 70), 0.6, 0.4, 0.6, 0.75, seed=2)


# ======================================================================================
# commercial
# ======================================================================================
def gondola(m, r, filled):
    rng = np.random.default_rng(71 + r + (0 if filled else 50))
    frame = (150, 150, 144)
    m.box(0, 4, 0, 16, 5, 28, (128, 128, 122), n=0.03)
    m.box(0, 4, 0, 16, 13, 2, (90, 92, 92), n=0.03)
    for x in (0, 15):
        m.box(x, 4, 0, x + 1, 13, 28, frame, n=0.03)
    for z in (2, 9, 16, 23):
        m.box(0, 5, z, 16, 13, z + 1, frame, n=0.03)
        m.box(1, 12, z, 15, 13, z + 1, (170, 166, 150), n=0, paint=True)   # price strip
        if filled:
            goods(m, 1, 15, 6, 12, z + 1, 6, rng, 0.8)
        else:
            goods(m, 1, 15, 6, 12, z + 1, 5, rng, 0.12)
    m.box(0, 4, 28, 16, 6, 30, (118, 50, 42), n=0.05)                       # header sign
    if not filled:
        m.box(4, 9, 2, 9, 13, 3, (150, 130, 90), n=0.1)                     # debris
    wear(m, 0.2, 8)


@prop("shelf_store", h=36)
def shelf_store(m, r):
    gondola(m, r, True)


@prop("shelf_store_empty", h=36)
def shelf_store_empty(m, r):
    gondola(m, r, False)


@prop("fridge_display", h=40)
def fridge_display(m, r):
    rng = np.random.default_rng(81)
    m.box(0, 4, 0, 16, 15, 32, (70, 74, 76), n=0.03)
    m.box(0, 4, 32, 16, 15, 35, (160, 156, 144), n=0.03)
    m.box(1, 14, 33, 15, 15, 34, (120, 52, 44), n=0, paint=True)
    m.box(0, 14, 0, 16, 15, 3, (50, 52, 54), n=0, paint=True)
    # glass doors: paint the front layer with bottles seen through tinted glass
    for x in range(1, 15):
        for z0 in (4, 12, 20):
            if rng.random() < 0.7:
                h = int(rng.integers(4, 7))
                col = np.array(GOODS[rng.integers(len(GOODS))]) * 0.55 + np.array(GL) * 0.45
                m.box(x, 14, z0, x + 1, 15, z0 + h, tuple(col), n=0.06)
            else:
                m.box(x, 14, z0, x + 1, 15, z0 + 7, (34, 42, 46), n=0.04)
        for z in (3, 11, 19, 27):
            m.box(x, 14, z, x + 1, 15, z + 1, (120, 124, 124), n=0)
        m.box(x, 14, 28, x + 1, 15, 31, (40, 48, 52), n=0.04)
    for x in (0, 8, 15):
        m.box(x, 14, 3, x + 1, 15, 32, (140, 144, 142), n=0.03)
    for x in (6, 10):
        m.box(x, 15, 12, x + 1, 16, 22, CH, n=0)
    for i in range(10):
        m.box(2 + i, 14, 30 - i * 2, 3 + i, 15, 31 - i * 2, (126, 146, 146), n=0, paint=True)
    wear(m, 0.2, 8)


@prop("checkout_counter", h=28)
def checkout_counter(m, r):
    m.box(0, 3, 0, 16, 13, 14, (138, 132, 118), n=0.04)
    m.box(0, 12, 1, 16, 13, 13, (118, 52, 44), n=0.04, paint=True)
    m.box(0, 3, 0, 16, 13, 1, (50, 50, 50), n=0, paint=True)
    m.box(0, 3, 14, 16, 13, 15, (150, 146, 134), n=0.04)
    m.box(1, 5, 15, 11, 11, 16, (40, 40, 42), n=0.03)                  # conveyor
    for x in range(1, 11, 2):
        m.box(x, 5, 15, x + 1, 11, 16, (52, 52, 54), n=0, paint=True)
    m.box(11, 4, 15, 12, 12, 17, CH, n=0)
    m.box(12, 5, 15, 15, 9, 16, (80, 90, 94), n=0.03)                    # scanner glass
    m.box(13, 9, 15, 15, 11, 22, SD, n=0.03)
    m.box(12, 9, 22, 15, 12, 24, (60, 66, 66), n=0.03)
    m.box(3, 6, 16, 6, 9, 18, (150, 128, 66), n=0.06)                    # abandoned goods
    wear(m, 0.22, 8)


@prop("cash_register", rot=1, h=16)
def cash_register(m, r):
    m.box(3, 4, 0, 13, 13, 4, (60, 60, 62), n=0.03)
    m.box(3, 12, 1, 13, 13, 3, (80, 80, 82), n=0, paint=True)
    m.box(8, 13, 1, 10, 14, 2, CH, n=0)
    for z in range(4, 8):
        m.box(3, 4, z, 13, 12 - (z - 4) * 2, z + 1, (70, 70, 72), n=0.03)
    m.put(B(m, 4, 5, 4, 12, 11, 8) & (np.floor(m.X) % 2 == 0) & (np.floor(m.Y) % 2 == 0), (146, 142, 132), n=0.04, paint=True)
    m.box(5, 4, 8, 11, 6, 12, (54, 54, 56), n=0.03)
    m.box(6, 5, 9, 10, 6, 11, (70, 96, 70), n=0, paint=True)
    wear(m, 0.2, 4)


@prop("freezer_chest", h=24)
def freezer_chest(m, r):
    m.rbox(0, 3, 0, 16, 13, 13, WH, r=1, top=False, n=0.03)
    m.box(0, 3, 13, 16, 13, 14, (150, 150, 144), n=0.03)
    m.box(1, 4, 13, 15, 12, 14, (64, 84, 90), n=0.04)
    for x in range(2, 14, 3):
        m.box(x, 5, 13, x + 2, 11, 14, (90, 110, 116), n=0.06, paint=True)
    m.box(1, 4, 13, 15, 5, 14, (120, 140, 140), n=0, paint=True)
    m.box(8, 4, 13, 9, 12, 14, CH, n=0)
    m.box(1, 12, 1, 15, 13, 3, (50, 50, 50), n=0, paint=True)
    m.stain(RU, 0.6, 0.35, 0.64, 0.78, zmax=5)
    wear(m, 0.25, 8)


@prop("crate_wood", rot=1, h=20)
def crate_wood(m, r):
    c = (128, 104, 72)
    m.box(2, 2, 0, 14, 14, 12, c, n=0.06, grain=0)
    m.cutbox(3, 2, 4, 13, 14, 5)
    m.cutbox(3, 2, 8, 13, 14, 9)
    m.cutbox(2, 3, 4, 14, 13, 5)
    m.cutbox(2, 3, 8, 14, 13, 9)
    m.box(2.5, 2.5, 1, 13.5, 13.5, 11, (60, 46, 34), n=0.05)
    m.box(2, 2, 11, 14, 14, 12, c, n=0.06, grain=0)
    for x0 in (2, 13):
        m.box(x0, 2, 0, x0 + 1, 14, 12, (110, 88, 60), n=0.05)
    m.box(5, 13, 1, 9, 14, 3, (60, 46, 34), n=0, paint=True)          # stencil mark
    wear(m, 0.25, 6, 0.16)


@prop("cardboard_box", rot=1, h=16)
def cardboard_box(m, r):
    c = (150, 120, 82)
    m.box(3, 4, 0, 13, 12, 8, c, n=0.05)
    m.box(3, 7, 7, 13, 9, 8, (178, 164, 120), n=0.03, paint=True)    # tape
    m.box(2, 4, 7, 3, 12, 8, tuple(np.array(c) * 0.9), n=0.05)       # opened flap
    m.box(6, 11, 3, 10, 12, 5, (60, 50, 40), n=0, paint=True)
    m.stain((100, 78, 52), 0.7, 0.4, 0.6, 0.75, zmax=4)


@prop("pallet", rot=1, h=8)
def pallet(m, r):
    c = (128, 106, 76)
    for y0 in (0, 7, 14):
        m.box(0, y0, 0, 16, y0 + 2, 1, tuple(np.array(c) * 0.85), n=0.06)
        for x0 in (0, 7, 14):
            m.box(x0, y0, 0, x0 + 2, y0 + 2, 2, tuple(np.array(c) * 0.8), n=0.06)
    for y0 in (0, 3, 6, 9, 11, 14):
        m.box(0, y0, 2, 16, y0 + 2, 3, c, n=0.08, grain=0)
    wear(m, 0.2, 3, 0.18)


# ======================================================================================
# institutional
# ======================================================================================
@prop("metal_locker", h=36)
def metal_locker(m, r):
    c = (76, 92, 98)
    m.box(2, 8, 0, 14, 15, 30, c, n=0.03)
    m.box(2, 8, 30, 14, 15, 31, (66, 80, 86), n=0.03)
    seam_x(m, 8, 14, 0, 30)
    for x0 in (3, 9):
        for z in (25, 26.5, 28):
            m.box(x0, 14, z, x0 + 4, 15, z + 0.6, (36, 40, 44), n=0, paint=True)
        m.box(x0 + 3, 15, 14, x0 + 4, 16, 17, CH, n=0)
        m.box(x0 + 1, 14, 20, x0 + 3, 15, 21, (160, 156, 140), n=0, paint=True)
    m.box(3, 14, 6, 5, 15, 9, (56, 66, 72), n=0, paint=True)          # dent
    m.stain(RU, 0.6, 0.35, 0.62, 0.78, zmax=8)
    wear(m, 0.22, 10)


@prop("filing_cabinet", h=28)
def filing_cabinet(m, r):
    c = (128, 126, 116)
    m.box(3, 4, 0, 13, 14, 21, c, n=0.03)
    for z in (5, 10, 15):
        seam_z(m, z, 13, 3, 13)
    for z in (2, 7, 12, 17):
        m.box(6, 14, z, 10, 15, z + 1, CH, n=0)
        m.box(7, 13, z + 1.5, 9, 14, z + 2.5, (170, 166, 150), n=0, paint=True)
    m.box(3.5, 14, 10, 12.5, 16, 14.5, c, n=0.03)                        # half-open drawer
    m.box(4, 13, 14.5, 12, 15, 16, PAPER, n=0.08)
    m.box(4, 13, 16, 7, 15, 17, (200, 196, 180), n=0.08)
    m.box(6, 8, 21, 11, 12, 23, (130, 110, 80), n=0.08)
    wear(m, 0.22, 8)


@prop("office_desk", h=28)
def office_desk(m, r):
    m.box(0, 4, 11, 16, 15, 12, (150, 142, 120), n=0.04)
    m.box(0, 4, 0, 1, 15, 11, SD, n=0.03)
    m.box(10, 4, 0, 16, 15, 11, (120, 120, 114), n=0.03)
    for z in (4, 8):
        seam_z(m, z, 14, 10, 16)
    for z in (2, 6, 9):
        m.box(12, 15, z, 14, 16, z + 1, CH, n=0)
    m.rbox(2, 4, 12, 9, 10, 19, (150, 144, 124), r=1, n=0.04)            # CRT monitor
    m.box(3, 9, 13, 8, 10, 18, (40, 46, 48), n=0.03, paint=True)
    m.box(4, 9, 16, 6, 10, 17, (90, 104, 104), n=0, paint=True)
    m.box(2, 11, 12, 9, 14, 13, (140, 134, 116), n=0.06)                  # keyboard
    m.box(11, 7, 12, 15, 12, 13, PAPER, n=0.06)
    m.cyl(13, 13, 1.2, 12, 14, (140, 60, 50), n=0.05)
    wear(m)


@prop("hospital_bed", foot=(1, 2), h=24)
def hospital_bed(m, r):
    frame = (150, 152, 148)
    for wx, wy in ((2, 3), (13, 3), (2, 28), (13, 28)):
        m.cyl(wx + 0.5, wy + 0.5, 1.2, 0, 2, (40, 40, 40), n=0)
        m.box(wx, wy, 2, wx + 1, wy + 1, 6, frame, n=0.03)
    m.box(1, 2, 6, 15, 30, 8, frame, n=0.03)
    m.box(2, 3, 8, 14, 29, 10, (136, 152, 146), n=0.04)                   # mattress
    for y in range(3, 12):                                                   # raised head
        z = 10 + (12 - y) * 0.9
        m.box(2, y, 8, 14, y + 1, z, (136, 152, 146), n=0.04)
    m.rbox(3, 3, 15, 13, 7, 18, (176, 176, 168), r=1, n=0.04)
    m.box(2, 14, 10, 14, 28, 11, (150, 160, 170), n=0.04)                 # sheet
    m.box(1, 1, 6, 15, 2, 18, frame, n=0.03)                               # head board
    m.box(1, 29, 6, 15, 30, 14, frame, n=0.03)                             # foot board
    m.box(1, 12, 10, 2, 26, 11, frame, n=0)                                # side rails
    m.box(14, 12, 10, 15, 26, 11, frame, n=0)
    m.box(14, 12, 13, 15, 26, 14, frame, n=0)
    for y in (12, 18, 25):
        m.box(14, y, 10, 15, y + 1, 14, frame, n=0)
    m.stain((100, 30, 26), 0.6, 0.3, 0.7, 0.8, seed=5)
    wear(m, 0.2, 6)


@prop("medical_cabinet", h=36)
def medical_cabinet(m, r):
    rng = np.random.default_rng(91)
    c = (172, 172, 164)
    m.box(2, 8, 0, 14, 15, 30, c, n=0.03)
    m.box(3, 14, 14, 13, 15, 29, (60, 76, 80), n=0.03)
    for z0 in (15, 22):
        for x in range(3, 13):
            if rng.random() < 0.6:
                col = np.array(((150, 120, 70), (170, 170, 160), (110, 70, 50), (90, 110, 120))[rng.integers(4)]) * 0.6 + np.array(GL) * 0.4
                m.box(x, 14, z0, x + 1, 15, z0 + int(rng.integers(2, 5)), tuple(col), n=0.05)
        m.box(3, 14, z0 - 1, 13, 15, z0, (140, 146, 144), n=0)
    seam_x(m, 8, 14, 0, 30)
    seam_z(m, 13, 14, 2, 14)
    m.box(4, 14, 26, 6, 15, 28, (130, 150, 150), n=0, paint=True)
    m.box(7, 15, 9, 9, 16, 11, CH, n=0)
    m.box(6, 15, 30, 10, 16, 33, (172, 172, 164), n=0.03)
    m.box(7.5, 15.5, 30.5, 8.5, 16, 32.5, (140, 44, 38), n=0)
    m.box(6.5, 15.5, 31, 9.5, 16, 32, (140, 44, 38), n=0)
    wear(m, 0.2, 8)


@prop("school_desk", h=24)
def school_desk(m, r):
    m.box(2, 3, 11, 14, 10, 12, (150, 120, 80), n=0.04, grain=0)
    m.box(2, 3, 8, 14, 10, 9, SD, n=0.03)
    m.box(3, 3, 9, 13, 10, 11, SD, n=0.03)
    m.cutbox(4, 5, 9, 12, 10, 11)
    m.box(5, 6, 9, 9, 9, 10.5, (96, 40, 36), n=0.06)
    for x in (3, 12):
        m.box(x, 4, 0, x + 1, 5, 8, SD, n=0)
        m.box(x, 4, 0, x + 1, 9, 1, SD, n=0)
    m.box(4, 11, 6, 12, 15, 7, (150, 120, 80), n=0.04)                     # chair
    m.box(4, 14, 7, 12, 15, 13, (150, 120, 80), n=0.04)
    for x in (4, 11):
        m.box(x, 11, 0, x + 1, 12, 6, SD, n=0)
        m.box(x, 14, 0, x + 1, 15, 6, SD, n=0)
    m.box(6, 4, 12, 10, 8, 13, PAPER, n=0.06)
    wear(m, 0.2, 6)


@prop("teacher_desk", h=28)
def teacher_desk(m, r):
    c = (112, 82, 56)
    m.box(0, 4, 11, 16, 14, 13, c, n=0.04, grain=0)
    m.box(0, 4, 0, 4, 14, 11, c, n=0.04)
    m.box(12, 4, 0, 16, 14, 11, c, n=0.04)
    m.box(4, 13, 2, 12, 14, 11, tuple(np.array(c) * 0.9), n=0.04)
    for x0 in (0, 12):
        for z in (4, 8):
            seam_z(m, z, 13, x0, x0 + 4)
        m.box(x0 + 1, 14, 6, x0 + 3, 15, 7, CH, n=0)
    m.box(2, 6, 13, 7, 10, 15, (70, 80, 100), n=0.06)                    # books
    m.box(2, 6, 15, 6, 10, 16, (110, 50, 40), n=0.06)
    m.box(9, 7, 13, 14, 12, 14, PAPER, n=0.06)
    m.cyl(12, 8, 1.2, 13, 15, (120, 30, 30), n=0.05)
    wear(m)


@prop("gun_rack", h=32)
def gun_rack(m, r):
    c = (86, 60, 40)
    m.box(1, 11, 0, 15, 14, 3, c, n=0.05)
    m.box(1, 11, 3, 2, 14, 26, c, n=0.05)
    m.box(14, 11, 3, 15, 14, 26, c, n=0.05)
    m.box(1, 11, 26, 15, 14, 27, c, n=0.05)
    m.box(1, 11, 3, 15, 12, 26, tuple(np.array(c) * 0.75), n=0.05)
    m.box(2, 12, 18, 14, 14, 19, c, n=0.05)
    for gx in (3, 6, 9, 12):
        if gx == 9:
            continue
        m.box(gx, 12, 3, gx + 1, 14, 9, (70, 46, 30), n=0.06)             # stock
        m.box(gx, 12.5, 9, gx + 1, 13.5, 24, (50, 52, 54), n=0.04)        # barrel
        m.box(gx, 13, 9, gx + 1, 14, 11, (40, 40, 42), n=0)
    m.box(2, 14, 14, 14, 15, 15, (120, 120, 118), n=0)                    # chain
    wear(m)


@prop("jail_bed", h=20)
def jail_bed(m, r):
    st = (104, 108, 108)
    m.box(1, 2, 7, 15, 15, 8, st, n=0.03)
    for x in (1, 14):
        for y in (2, 14):
            m.box(x, y, 0, x + 1, y + 1, 7, st, n=0.03)
    m.box(2, 3, 8, 14, 14, 9, (120, 116, 96), n=0.06)                      # thin mattress
    m.put(B(m, 2, 3, 8, 14, 14, 9) & (np.floor(m.Y) % 3 == 0), (96, 92, 76), n=0.04, paint=True)
    m.rbox(3, 3, 9, 13, 6, 10.5, (150, 146, 128), r=1, n=0.04)
    m.box(1, 2, 8, 15, 3, 13, st, n=0.03)
    m.stain((80, 64, 40), 0.6, 0.4, 0.6, 0.75)
    wear(m, 0.22, 5)


# ======================================================================================
# workshop
# ======================================================================================
@prop("workbench", h=36)
def workbench(m, r):
    c = (120, 92, 62)
    m.box(0, 3, 12, 16, 15, 14, c, n=0.06, grain=0)
    legs(m, 0, 3, 16, 15, 12, (96, 72, 50), t=2)
    m.box(0, 3, 3, 16, 15, 4, (96, 72, 50), n=0.06)
    m.box(0, 3, 14, 16, 4, 30, (112, 100, 80), n=0.04)                    # pegboard
    m.put(B(m, 0, 3, 14, 16, 5, 30) & (np.floor(m.X) % 2 == 0) & (np.floor(m.Z) % 2 == 0), (70, 62, 50), n=0, paint=True)
    m.box(3, 4, 20, 4, 5, 27, (130, 134, 134), n=0)                        # wrench
    m.box(2.5, 4, 26, 4.5, 5, 28, (130, 134, 134), n=0)
    m.box(7, 4, 19, 8, 5, 26, (92, 64, 40), n=0)                           # hammer
    m.box(6, 4, 25, 9, 5, 27, (70, 70, 72), n=0)
    m.box(11, 4, 18, 14, 5, 22, (130, 40, 34), n=0.04)                     # saw handle
    m.box(10, 4, 22, 15, 5, 28, (140, 144, 144), n=0.04)
    m.box(12, 12, 14, 15, 15, 17, (60, 70, 74), n=0.03)                    # vise
    m.box(2, 8, 14, 7, 12, 15, (150, 146, 136), n=0.08)
    m.box(4, 6, 4, 9, 13, 8, (110, 60, 44), n=0.06)                        # toolbox below
    wear(m, 0.25, 10, 0.2)


@prop("toolbox_cabinet", h=28)
def toolbox_cabinet(m, r):
    c = (124, 48, 40)
    m.box(2, 5, 1, 14, 14, 15, c, n=0.03)
    m.box(2, 5, 15, 14, 14, 22, c, n=0.03)
    m.box(2, 5, 22, 14, 14, 23, (100, 40, 34), n=0.03)
    for z in (4, 7, 10, 13, 18, 20):
        seam_z(m, z, 13, 2, 14, 0.5)
        m.box(4, 14, z - 1.5, 12, 15, z - 0.5, CH, n=0)
    for x, y in ((2, 5), (13, 5), (2, 13), (13, 13)):
        m.box(x, y, 0, x + 1, y + 1, 1, BK, n=0)
    m.box(4, 8, 23, 11, 9, 24, (100, 100, 100), n=0)
    m.stain((60, 40, 30), 0.5, 0.35, 0.6, 0.75)
    wear(m, 0.22, 8)


@prop("tire_stack", rot=1, h=20)
def tire_stack(m, r):
    rng = np.random.default_rng(3)
    for i in range(4):
        cx, cy = 8 + rng.uniform(-0.8, 0.8), 8 + rng.uniform(-0.8, 0.8)
        z0 = i * 3.5
        R = (m.X - cx) ** 2 + (m.Y - cy) ** 2
        ring = (R <= 6.2 ** 2) & (R >= 3.0 ** 2) & (m.Z > z0) & (m.Z < z0 + 3.5)
        tread = (np.floor(np.arctan2(m.Y - cy, m.X - cx) * 6) % 2 == 0)
        m.put(ring, lambda X, Y, Z: np.full((len(X), 3), 38.0), n=0.06)
        m.put(ring & tread & (R > 5.4 ** 2), (28, 28, 28), n=0.04, paint=True)
    wear(m, 0.15, 4, 0.1)


@prop("car_lift", rot=1, foot=(2, 3), h=44)
def car_lift(m, r):
    y = (150, 126, 52)
    for x0 in (1, 27):
        m.box(x0 - 1, 18, 0, x0 + 5, 30, 1, (90, 92, 92), n=0.04)
        m.box(x0, 21, 1, x0 + 4, 27, 38, y, n=0.05)
        m.box(x0 + 1, 22, 1, x0 + 3, 26, 38, tuple(np.array(y) * 0.8), n=0.05, paint=True)
        for ay in (14, 34):
            m.box(x0 + (2 if x0 < 10 else -4), min(ay, 24), 8, x0 + (6 if x0 < 10 else 2), max(ay, 24), 9, (60, 62, 64), n=0.04)
    m.box(1, 22, 38, 31, 26, 40, y, n=0.05)
    m.seg((3, 21, 30), (3, 19, 4), 0.5, (30, 30, 30))
    m.stain(RU, 0.5, 0.3, 0.6, 0.75, seed=3)
    m.stain((40, 36, 30), 0.6, 0.25, 0.6, 0.75, zmax=2, seed=4)
    wear(m, 0.25, 8)


@prop("oil_barrel", rot=1, h=20)
def oil_barrel(m, r):
    c = (64, 82, 98)
    m.cyl(8, 8, 4.6, 0, 15, c, n=0.04)
    for z in (4, 10):
        m.cyl(8, 8, 4.9, z, z + 1, tuple(np.array(c) * 0.75), n=0.04)
    m.cyl(8, 8, 4.0, 14.5, 15.5, (70, 84, 96), n=0.04)
    m.box(9, 6, 15, 10, 7, 16, (40, 40, 40), n=0)
    m.stain(RU, 0.85, 0.3, 0.55, 0.72, seed=7)
    m.stain((30, 28, 26), 0.6, 0.4, 0.66, 0.8, seed=8)
    wear(m, 0.2, 5)


@prop("shelf_metal", h=36)
def shelf_metal(m, r):
    rng = np.random.default_rng(61 + r)
    st = (110, 112, 110)
    for x in (0, 15):
        for y in (6, 13):
            m.box(x, y, 0, x + 1, y + 1, 31, st, n=0.03)
    for z in (1, 10, 19, 28):
        m.box(0, 6, z, 16, 14, z + 1, st, n=0.03)
    m.box(1, 7, 2, 7, 13, 7, (148, 120, 82), n=0.06)                      # boxes
    m.box(8, 8, 2, 13, 13, 5, (148, 120, 82), n=0.06)
    m.cyl(4, 10, 2.4, 11, 16, (120, 120, 116), n=0.05)                     # paint cans
    m.cyl(9, 10, 2.4, 11, 15, (90, 60, 40), n=0.05)
    m.cyl(13, 11, 1.8, 11, 14, (60, 90, 70), n=0.05)
    goods(m, 1, 15, 7, 13, 20, 6, rng, 0.6, [(120, 70, 40), (90, 90, 90), (60, 70, 80), (140, 120, 60)])
    m.box(2, 8, 29, 12, 13, 32, (130, 44, 38), n=0.04)                     # toolbox
    m.stain(RU, 0.5, 0.3, 0.62, 0.78)
    wear(m, 0.22, 10)


# ======================================================================================
# street / outdoor
# ======================================================================================
@prop("gas_pump", h=36)
def gas_pump(m, r):
    m.box(1, 3, 0, 15, 13, 2, CON, n=0.05)
    red, wh = (128, 52, 44), (172, 168, 156)
    m.box(4, 5, 2, 12, 11, 26, wh, n=0.03)
    m.box(4, 5, 2, 12, 11, 8, red, n=0.03)
    m.box(4, 5, 22, 12, 11, 26, red, n=0.03)
    m.box(4, 5, 26, 12, 11, 27, (100, 40, 34), n=0.03)
    m.box(5, 10, 14, 11, 11, 20, (40, 46, 46), n=0.03, paint=True)        # display
    for x in (6, 8, 10):
        m.box(x, 10, 17, x + 1, 11, 18, (120, 120, 80), n=0, paint=True)
    m.box(5, 10, 10, 11, 11, 12, (60, 60, 60), n=0, paint=True)
    m.box(12, 7, 12, 13, 9, 16, (40, 40, 40), n=0)                          # nozzle holster
    m.box(13, 7, 13, 14, 8, 17, (50, 50, 50), n=0)
    m.seg((12.5, 8, 12), (14, 11, 3), 0.6, (30, 30, 30))
    m.seg((14, 11, 3), (13, 13, 2.5), 0.6, (30, 30, 30))
    m.stain(RU, 0.5, 0.3, 0.6, 0.75)
    wear(m, 0.25, 8, 0.2)


@prop("street_lamp", rot=1, h=80, pad=12)
def street_lamp(m, r):
    c = (62, 70, 66)
    m.cyl(8, 8, 2.2, 0, 3, c, n=0.04)
    m.cyl(8, 8, 1.2, 3, 72, c, n=0.04)
    m.seg((8, 8, 70), (8, 18, 73), 0.8, c)
    m.box(6, 16, 71, 10, 23, 74, (56, 60, 58), n=0.04)
    m.box(6.5, 17, 70.5, 9.5, 22, 71, (196, 188, 150), n=0)
    m.stain(RU, 0.5, 0.3, 0.6, 0.75)
    wear(m, 0.2, 12, 0.1)


@prop("mailbox", rot=1, h=28)
def mailbox(m, r):
    m.box(7, 7, 0, 9, 9, 16, (92, 72, 50), n=0.06, grain=2)
    m.box(5, 4, 16, 11, 12, 17, (92, 72, 50), n=0.06)
    m.cyly(8, 19, 3.4, 4, 12, (100, 104, 104), n=0.04)
    m.box(4.5, 11, 16, 11.5, 12, 22, (86, 90, 92), n=0.03)
    m.box(11, 7, 18, 12, 8, 25, (130, 44, 38), n=0)
    m.box(11, 7, 23, 12, 10, 25, (130, 44, 38), n=0)
    m.stain(RU, 0.6, 0.35, 0.6, 0.75)
    wear(m, 0.2, 6)


@prop("bench", h=24)
def bench(m, r):
    iron = (44, 46, 44)
    wood = (118, 92, 62)
    for x in (1, 14):
        m.box(x, 4, 0, x + 1, 5, 6, iron, n=0)
        m.box(x, 11, 0, x + 1, 12, 6, iron, n=0)
        m.box(x, 4, 6, x + 1, 12, 7, iron, n=0)
        m.box(x, 3, 6, x + 1, 4, 16, iron, n=0)
        m.box(x, 10, 9, x + 1, 12, 10, iron, n=0)
    for y in (5, 7, 9, 11):
        m.box(0, y, 6, 16, y + 1.5, 7, wood, n=0.08, grain=0)
    for z in (9, 12, 15):
        m.box(0, 3.4, z, 16, 4.4, z + 2, wood, n=0.08, grain=0)
    m.cutbox(9, 7, 6, 12, 9, 7)                                              # missing slat piece
    m.stain((70, 84, 46), 0.5, 0.3, 0.62, 0.76, seed=3)
    wear(m, 0.2, 6)


@prop("fire_hydrant", rot=1, h=16)
def fire_hydrant(m, r):
    c = (134, 54, 42)
    m.cyl(8, 8, 3.0, 0, 1.5, c, n=0.05)
    m.cyl(8, 8, 2.2, 1, 9, c, n=0.05)
    m.ell(8, 8, 9.5, 2.4, 2.4, 1.8, c, n=0.05)
    m.cyl(8, 8, 0.8, 10, 12, (100, 100, 96), n=0)
    m.cylx(8, 6, 1.3, 3, 13, c, n=0.05)
    m.cyly(8, 6, 1.6, 8, 11.5, c, n=0.05)
    m.cyly(8, 6, 1.0, 11, 12, (100, 100, 96), n=0)
    m.stain((150, 140, 120), 0.6, 0.4, 0.62, 0.75, seed=4)                  # chipped paint
    m.stain(RU, 0.5, 0.35, 0.62, 0.78, seed=5)
    wear(m, 0.2, 4)


@prop("trash_can", rot=1, h=20)
def trash_can(m, r):
    c = (116, 120, 116)
    m.cyl(8, 8, 4.3, 0, 13, c, n=0.04)
    th = np.arctan2(m.Y - 8, m.X - 8)
    m.put(((m.X - 8) ** 2 + (m.Y - 8) ** 2 <= 4.3 ** 2) & (np.floor(th * 5) % 2 == 0) & (m.Z < 13), tuple(np.array(c) * 0.86), n=0.03, paint=True)
    m.cyl(8, 8, 3.4, 12, 13.5, (30, 34, 30), n=0.08)
    m.ell(7, 8, 14, 3.6, 3.6, 2.6, (34, 40, 36), n=0.1)                     # trash bag
    m.box(3, 9, 0, 9, 14, 1, (130, 120, 96), n=0.1)                         # spilled litter
    m.box(9, 12, 0, 11, 14, 1, (150, 140, 120), n=0.1)
    m.stain(RU, 0.5, 0.35, 0.62, 0.8)
    wear(m, 0.25, 6)


@prop("dumpster", foot=(2, 1), h=28)
def dumpster(m, r):
    g = (58, 76, 60)
    m.box(1, 2, 2, 31, 15, 18, g, n=0.04)
    for x0 in (1, 30):
        m.box(x0, 2, 0, x0 + 1, 3, 2, BK, n=0)
        m.box(x0, 14, 0, x0 + 1, 15, 2, BK, n=0)
    m.box(1, 14, 6, 31, 15, 8, tuple(np.array(g) * 0.8), n=0.04)          # rib
    m.box(4, 14, 10, 9, 15, 13, (150, 146, 130), n=0, paint=True)          # faded label
    m.cutbox(2, 3, 12, 30, 14, 18)
    m.box(2, 3, 12, 30, 14, 14, (40, 44, 40), n=0.1)                        # trash level
    m.ell(9, 8, 16, 5, 4, 3, (30, 34, 32), n=0.1)
    m.ell(20, 9, 15, 4, 4, 2.5, (110, 100, 80), n=0.1)
    m.box(1, 1, 18, 16, 15, 19, (36, 38, 36), n=0.04)                       # closed lid
    m.box(16, 0, 18, 31, 2, 30, (36, 38, 36), n=0.04)
    m.stain(RU, 0.7, 0.3, 0.58, 0.75, seed=3)
    wear(m, 0.25, 8, 0.2)


@prop("traffic_cone", rot=1, h=16)
def traffic_cone(m, r):
    m.box(4, 4, 0, 12, 12, 1, (40, 40, 40), n=0.04)
    for z in range(1, 12):
        rr = 3.4 - (z - 1) * 0.27
        col = (174, 92, 44) if not (5 <= z <= 6 or 8 <= z <= 9) else (176, 174, 164)
        m.cyl(8, 8, rr, z, z + 1, col, n=0.04)
    wear(m, 0.25, 4, 0.12)


@prop("bus_stop", foot=(2, 1), h=44)
def bus_stop(m, r):
    st = (80, 86, 88)
    for x in (1, 30):
        for y in (2, 13):
            m.box(x, y, 0, x + 1, y + 1, 38, st, n=0.03)
    m.box(0, 1, 38, 32, 16, 40, (70, 74, 76), n=0.03)
    m.box(1, 2, 3, 31, 3, 36, (56, 74, 78), n=0.04)                         # back glass
    m.box(2, 2, 6, 12, 3, 34, (150, 140, 112), n=0.06, paint=True)         # ad poster
    m.box(3, 2, 20, 11, 3, 31, (110, 60, 50), n=0.06, paint=True)
    m.box(1, 3, 3, 2, 13, 36, (56, 74, 78), n=0.04)                         # side glass
    for i in range(8):
        m.box(14 + i, 2, 30 - i * 2, 15 + i, 3, 31 - i * 2, (130, 150, 150), n=0, paint=True)
    m.box(4, 4, 7, 28, 8, 8, (110, 86, 60), n=0.06, grain=0)                # bench
    for x in (5, 26):
        m.box(x, 5, 0, x + 1, 7, 7, st, n=0)
    m.cutbox(20, 2, 3, 26, 3, 14)                                            # smashed pane
    m.stain((70, 84, 46), 0.4, 0.3, 0.64, 0.78, seed=2)
    wear(m, 0.2, 10)


@prop("picnic_table", foot=(2, 1), h=20)
def picnic_table(m, r):
    w = (118, 98, 72)
    for y in (4, 6.5, 9, 11.5):
        m.box(1, y, 11, 31, y + 2, 12, w, n=0.08, grain=0)
    for y in (0.5, 13):
        m.box(2, y, 7, 30, y + 2.5, 8, w, n=0.08, grain=0)
    for x in (5, 26):
        m.seg((x, 2, 0), (x, 8, 11), 0.6, (100, 82, 60))
        m.seg((x, 14, 0), (x, 8, 11), 0.6, (100, 82, 60))
        m.box(x - 0.5, 0.5, 6, x + 0.5, 15.5, 7, (100, 82, 60), n=0)
    m.stain((70, 84, 46), 0.5, 0.3, 0.62, 0.76, seed=3)
    wear(m, 0.2, 6)


@prop("well", rot=1, h=44, pad=1)
def well(m, r):
    R = (m.X - 8) ** 2 + (m.Y - 8) ** 2
    stones = (R <= 7.2 ** 2) & (R >= 5 ** 2) & (m.Z < 11)
    m.put(stones, lambda X, Y, Z: np.array([118, 114, 106]) * (0.75 + 0.35 * ihash(np.floor(np.arctan2(Y - 8, X - 8) * 3 + np.floor(Z / 3) * 0.5), np.floor(Z / 3), seed=4))[:, None], n=0.05)
    mort = stones & (np.floor(m.Z) % 3 == 0)
    m.put(mort, (84, 80, 74), n=0.05, paint=True)
    m.put((R < 5 ** 2) & (m.Z > 7) & (m.Z < 8), (24, 28, 30), n=0.03)
    for x in (1.5, 14.5):
        m.box(x - 0.8, 7.2, 10, x + 0.8, 8.8, 32, (92, 72, 50), n=0.06, grain=2)
    m.cylx(8, 26, 0.9, 1, 15, (100, 80, 56), n=0.05)
    m.seg((8, 8, 25), (8, 8, 18), 0.4, (140, 120, 80))
    m.cyl(8, 8, 1.6, 15, 18, (90, 80, 70), n=0.05)
    for i in range(7):
        z = 31 + i * 1.3
    for i in range(8):
        m.box(-1, -1 + i, 31 + i * 0.9, 17, i + 0, 32 + i * 0.9, (88, 64, 48), n=0.06)
        m.box(-1, 16 - i, 31 + i * 0.9, 17, 17 - i, 32 + i * 0.9, (78, 58, 44), n=0.06)
    m.stain((70, 84, 46), 0.6, 0.3, 0.6, 0.75, zmax=6, seed=2)
    wear(m, 0.25, 6)


@prop("hay_bale", rot=1, h=16)
def hay_bale(m, r):
    m.rbox(1, 3, 0, 15, 13, 8, (150, 128, 74), r=0.8, n=0.12, grain=0)
    m.put(B(m, 0, 0, 0, 16, 16, 9) & (m.rng.random(m.shape) > 0.7), (122, 100, 56), n=0.1, paint=True)
    for x in (5, 11):
        m.box(x, 2.6, 0, x + 1, 13.4, 8.4, (104, 82, 50), n=0, paint=True)
    wear(m, 0.25, 4)


@prop("log_pile", rot=1, h=16)
def log_pile(m, r):
    rng = np.random.default_rng(4)
    rows = [(4, 2.2), (3, 6.0), (2, 9.8)]
    for n, z in rows:
        for i in range(n):
            y = 8 + (i - (n - 1) / 2) * 4.2 + rng.uniform(-0.3, 0.3)
            x0, x1 = 1 + rng.uniform(0, 1.5), 15 - rng.uniform(0, 1.5)
            m.cylx(y, z, 2.0, x0, x1, (84, 64, 46), n=0.08, grain=0)
            end = ((m.Y - y) ** 2 + (m.Z - z) ** 2 <= 4.0) & (m.X > x1 - 1) & (m.X < x1)
            m.put(end, (164, 136, 96), n=0.08)
            m.put(end & ((m.Y - y) ** 2 + (m.Z - z) ** 2 <= 1.2), (130, 104, 70), n=0.04, paint=True)
    wear(m, 0.2, 4)


@prop("rock", rot=1, h=16, pad=1)
def rock(m, r):
    n = fbm3(m.X, m.Y, m.Z, 0.22, 3, 77)
    d = ((m.X - 8) / 7) ** 2 + ((m.Y - 8) / 6) ** 2 + ((m.Z + 1) / 8) ** 2
    m.put(d + (n - 0.5) * 0.7 < 1.0, (112, 110, 104), n=0.1)
    m.stain((80, 96, 56), 0.7, 0.3, 0.58, 0.72, seed=2)
    m.stain((86, 84, 80), 0.6, 0.4, 0.55, 0.7, seed=3)


# ---- vegetation -------------------------------------------------------------------------
def foliage(m, centers, cols, density=0.48, freq=0.32, seed=1, holes=0.2):
    X, Y, Z = m.X, m.Y, m.Z
    inside = np.zeros(m.shape, bool)
    for cx, cy, cz, rx, ry, rz in centers:
        inside |= ((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2 + ((Z - cz) / rz) ** 2 <= 1.0
    n = fbm3(X, Y, Z, freq, 3, seed)
    leaf = inside & (n > density - 0.12) | (inside & (m.rng.random(m.shape) > 1 - holes))
    leaf &= m.rng.random(m.shape) > holes * 0.5
    cols = np.array(cols, float)

    C = np.array(centers, float)

    def colfn(x, y, z):
        k = ihash(np.floor(x / 2), np.floor(y / 2), np.floor(z / 2), seed=seed) * len(cols)
        c = cols[k.astype(int) % len(cols)]
        # shade each clump: lit on its upper-left, dark underneath
        mem = ((x[:, None] - C[:, 0]) / C[:, 3]) ** 2 + ((y[:, None] - C[:, 1]) / C[:, 4]) ** 2 + ((z[:, None] - C[:, 2]) / C[:, 5]) ** 2
        j = mem.argmin(1)
        t = np.clip((z - C[j, 2]) / C[j, 5] - 0.35 * (x - C[j, 0]) / C[j, 3] - 0.2 * (y - C[j, 1]) / C[j, 4], -1, 1)
        zz = (z - z.min()) / max(1.0, z.max() - z.min())
        return c * (0.62 + 0.32 * (t + 1) / 2 + 0.16 * zz)[:, None]
    m.put(leaf, colfn, n=0.06, mat=2)


def branch(m, p, d, L, r, depth, rng, col):
    d = np.asarray(d, float)
    d /= np.linalg.norm(d)
    q = np.asarray(p, float) + d * L
    m.seg(p, q, r, col, r1=max(0.5, r * 0.65), n=0.06)
    if depth <= 0:
        return [q]
    tips = []
    for _ in range(int(rng.integers(2, 4))):
        nd = d + rng.normal(0, 0.55, 3)
        nd[2] = abs(nd[2]) * 0.8 + 0.2
        tips += branch(m, q, nd, L * rng.uniform(0.55, 0.75), max(0.5, r * 0.65), depth - 1, rng, col)
    return tips


@prop("tree_oak", rot=1, h=84, pad=24)
def tree_oak(m, r):
    rng = np.random.default_rng(12)
    bark = (70, 56, 44)
    m.seg((8, 8, 0), (8.5, 8, 30), 3.2, bark, r1=2.2, n=0.08)
    for dx, dy in ((3, 0), (-3, 1), (0, 3), (1, -3)):
        m.seg((8, 8, 3), (8 + dx * 1.3, 8 + dy * 1.3, 0), 1.6, bark, r1=0.8, n=0.08)
    tips = branch(m, (8.5, 8, 28), (0.2, 0, 1), 11, 2.0, 2, rng, bark)
    centers = [(8, 8, 48, 13, 13, 9)]
    for t in tips:
        centers.append((t[0], t[1], t[2] + 3, rng.uniform(7, 10), rng.uniform(7, 10), rng.uniform(5.5, 7.5)))
    for k in range(6):
        a = k / 6 * 2 * np.pi + 0.4
        centers.append((8 + np.cos(a) * 13, 8 + np.sin(a) * 13, 40 + rng.uniform(-3, 5), 7, 7, 5.5))
    foliage(m, centers, [(58, 76, 40), (70, 86, 44), (52, 68, 36), (80, 90, 48), (72, 76, 40)], 0.47, 0.3, 21)


@prop("tree_pine", rot=1, h=84, pad=16)
def tree_pine(m, r):
    rng = np.random.default_rng(13)
    m.cyl(8, 8, 1.8, 0, 70, (66, 50, 40), n=0.08)
    X, Y, Z = m.X - 8, m.Y - 8, m.Z
    rad = np.sqrt(X ** 2 + Y ** 2)
    tier = ((Z - 10) % 11) / 11.0
    R = (16.5 * np.clip(1 - (Z - 10) / 66, 0, 1)) * (0.55 + 0.45 * tier) + 1
    n = fbm3(m.X, m.Y, m.Z, 0.35, 3, 31)
    ang = np.arctan2(Y, X)
    spokes = 0.75 + 0.25 * np.cos(ang * 7 + Z * 0.3)
    leaf = (rad < R * spokes + (n - 0.5) * 4) & (Z > 9) & (rad > 0.5 * R - 3) & (Z < 78)
    leaf &= (n > 0.3) | (rad < R * 0.6)
    cols = np.array([(38, 56, 40), (46, 64, 44), (32, 48, 36), (54, 70, 48)], float)

    def colfn(x, y, z):
        k = ihash(np.floor(x / 2), np.floor(y / 2), np.floor(z / 2), seed=5) * 4
        return cols[k.astype(int) % 4] * (0.8 + 0.35 * tier_of(z))[:, None]

    def tier_of(z):
        return ((z - 10) % 11) / 11.0
    m.put(leaf, colfn, n=0.08, mat=2)


@prop("tree_birch", rot=1, h=76, pad=16)
def tree_birch(m, r):
    rng = np.random.default_rng(14)
    bark = (172, 168, 156)
    m.seg((8, 8, 0), (9.5, 8.5, 56), 1.6, bark, r1=1.0, n=0.05)
    mark = (m.m > 0) & (ihash(np.floor(m.Z / 1.5), np.floor(np.arctan2(m.Y - 8, m.X - 8) * 2), seed=3) > 0.72)
    m.put(mark, (44, 42, 40), n=0.05, paint=True)
    tips = branch(m, (9, 8.3, 30), (0.3, 0.1, 1), 10, 1.0, 2, rng, (150, 146, 136))
    centers = [(9, 8, 52, 11, 11, 15)]
    for t in tips:
        centers.append((t[0], t[1], t[2] + 2, rng.uniform(5, 7), rng.uniform(5, 7), rng.uniform(5, 7)))
    foliage(m, centers, [(104, 114, 60), (92, 104, 54), (118, 120, 66), (84, 96, 50)], 0.5, 0.36, 22, 0.3)


@prop("tree_dead", rot=1, h=72, pad=18)
def tree_dead(m, r):
    rng = np.random.default_rng(15)
    bark = (76, 70, 64)
    m.seg((8, 8, 0), (8, 9, 26), 2.8, bark, r1=1.8, n=0.1)
    for dx, dy in ((3, 0), (-3, 1), (0, 3)):
        m.seg((8, 8, 3), (8 + dx * 1.3, 8 + dy * 1.3, 0), 1.4, bark, r1=0.7, n=0.08)
    branch(m, (8, 9, 24), (0.4, 0.1, 1), 14, 1.8, 3, rng, bark)
    m.stain((60, 66, 50), 0.5, 0.3, 0.6, 0.75, seed=3)


@prop("bush", rot=1, h=24, pad=4)
def bush(m, r):
    rng = np.random.default_rng(16)
    centers = [(8, 8, 6, 8, 8, 6.5)] + [(8 + rng.uniform(-4, 4), 8 + rng.uniform(-4, 4), rng.uniform(5, 10), 5, 5, 4) for _ in range(4)]
    m.seg((8, 8, 0), (8, 8, 5), 1.0, (66, 52, 40))
    foliage(m, centers, [(56, 74, 40), (66, 82, 44), (46, 62, 34), (80, 88, 46)], 0.45, 0.4, 23, 0.15)
    berries = (m.m == 2) & (m.rng.random(m.shape) > 0.985)
    m.put(berries, (110, 44, 40), n=0.05, paint=True)


@prop("hedge", rot=1, h=28)
def hedge(m, r):
    n = fbm3(m.X, m.Y, m.Z, 0.4, 2, 41)
    body = B(m, 0, 1, 0, 16, 15, 18) & ((n > 0.32) | B(m, 0.5, 2, 0, 15.5, 14, 17))
    m.put(body, lambda X, Y, Z: np.array([(46, 64, 36), (56, 74, 40), (40, 56, 32)], float)[(ihash(np.floor(X / 2), np.floor(Y / 2), np.floor(Z / 2), seed=6) * 3).astype(int) % 3] * (0.8 + 0.3 * (Z / 18))[:, None], n=0.1, mat=2)
    sprig = B(m, 0, 0, 16, 16, 16, 21) & (fbm3(m.X, m.Y, m.Z, 0.5, 2, 42) > 0.62)
    m.put(sprig, (62, 80, 44), n=0.1, mat=2)


def tuft(m, seed, n, hmin, hmax, cols, heads=None):
    rng = np.random.default_rng(seed)
    for i in range(n):
        bx, by = 8 + rng.normal(0, 2.2), 8 + rng.normal(0, 2.2)
        h = rng.uniform(hmin, hmax)
        lean = rng.normal(0, 1.2, 2)
        col = cols[rng.integers(len(cols))]
        m.seg((bx, by, 0), (bx + lean[0], by + lean[1], h), 0.5, col, n=0.06)
        if heads is not None and rng.random() < 0.5:
            m.box(np.floor(bx + lean[0]), np.floor(by + lean[1]), np.floor(h), np.floor(bx + lean[0]) + 1, np.floor(by + lean[1]) + 1, np.floor(h) + 1, heads[rng.integers(len(heads))], n=0.05)


@prop("grass_tuft_0", rot=1, h=16)
def grass_tuft_0(m, r):
    tuft(m, 1, 16, 2, 6, [(60, 78, 40), (74, 90, 46), (50, 66, 34)])


@prop("grass_tuft_1", rot=1, h=20)
def grass_tuft_1(m, r):
    tuft(m, 2, 18, 4, 10, [(110, 100, 60), (90, 90, 50), (126, 112, 70)])


@prop("grass_tuft_2", rot=1, h=20)
def grass_tuft_2(m, r):
    tuft(m, 3, 14, 3, 9, [(66, 82, 42), (80, 92, 50)], heads=[(140, 126, 84), (122, 110, 72)])


@prop("flowers", rot=1, h=16)
def flowers(m, r):
    tuft(m, 4, 16, 2, 7, [(62, 80, 42), (72, 88, 46)], heads=[(150, 100, 108), (170, 160, 104), (130, 118, 150), (178, 174, 164)])


# ======================================================================================
# survival / player-built
# ======================================================================================
ROUGH = (108, 94, 74)


@prop("rain_collector", rot=1, h=36, pad=1)
def rain_collector(m, r):
    m.cyl(8, 8, 4.8, 0, 14, (60, 84, 104), n=0.05)
    for z in (4, 9):
        m.cyl(8, 8, 5.0, z, z + 1, (50, 72, 90), n=0.05)
    for x, y in ((1, 1), (14, 1), (1, 14), (14, 14)):
        m.box(x, y, 0, x + 1, y + 1, 24, ROUGH, n=0.08, grain=2)
    X, Y, Z = m.X - 8, m.Y - 8, m.Z
    tarp = (np.maximum(np.abs(X), np.abs(Y)) <= 7.5) & (np.abs(Z - (18 + 0.6 * np.maximum(np.abs(X), np.abs(Y)))) < 0.6)
    m.put(tarp & (np.maximum(np.abs(X), np.abs(Y)) > 2), (70, 84, 62), n=0.08)
    m.cyl(8, 8, 1.0, 14, 19, (40, 40, 40), n=0)
    m.box(12, 6, 3, 15, 7, 4, (130, 130, 120), n=0)
    wear(m, 0.25, 6)


@prop("generator", rot=1, h=20)
def generator(m, r):
    fr = (40, 42, 44)
    for x in (2, 13):
        for y in (4, 11):
            m.box(x, y, 0, x + 1, y + 1, 11, fr, n=0)
    m.box(2, 4, 0, 14, 12, 1, fr, n=0)
    m.box(2, 4, 10, 14, 12, 11, fr, n=0)
    m.box(4, 5, 1, 10, 11, 8, (150, 126, 52), n=0.05)
    m.box(4, 5, 8, 12, 11, 11, (138, 48, 40), n=0.05)
    m.box(7, 7, 11, 9, 9, 12, (60, 60, 60), n=0)
    m.box(10, 6, 1, 13, 11, 6, (70, 72, 74), n=0.04)
    m.box(10, 10, 2, 13, 11, 5, (40, 40, 40), n=0, paint=True)
    m.cyly(5, 4, 1.0, 11, 13, (90, 90, 88), n=0)
    m.stain((40, 34, 30), 0.6, 0.35, 0.58, 0.75)
    wear(m, 0.25, 5)


def campfire_base(m):
    rng = np.random.default_rng(17)
    for i in range(10):
        a = i / 10 * 2 * np.pi
        m.ell(8 + np.cos(a) * 5.5, 8 + np.sin(a) * 5.5, 1, 1.6, 1.6, 1.6, (104, 100, 94), n=0.1)
    m.cyl(8, 8, 4, 0, 1, (50, 48, 46), n=0.12)
    for a in (0.3, 1.9, 3.5, 5.0):
        m.seg((8 + np.cos(a) * 4, 8 + np.sin(a) * 4, 1), (8 - np.cos(a) * 0.5, 8 - np.sin(a) * 0.5, 4.5), 1.0, (64, 48, 36), n=0.08)


@prop("campfire", rot=1, h=12)
def campfire(m, r):
    campfire_base(m)
    m.put(B(m, 0, 0, 0, 16, 16, 6) & (m.m > 0) & (m.rng.random(m.shape) > 0.75), (40, 38, 36), n=0.05, paint=True)


@prop("campfire_lit", rot=1, h=24)
def campfire_lit(m, r):
    campfire_base(m)
    X, Y, Z = m.X - 8, m.Y - 8, m.Z
    n = fbm3(m.X, m.Y, m.Z, 0.4, 2, 9)
    R = 3.2 * np.clip(1 - (Z - 2) / 12, 0, 1)
    fl = (X ** 2 + Y ** 2 < (R + (n - 0.5) * 3) ** 2) & (Z > 2) & (Z < 14)

    def fc(x, y, z):
        t = np.clip((z - 2) / 11, 0, 1)
        lo = np.array([255, 226, 140])
        hi = np.array([200, 80, 24])
        return lo * (1 - t[:, None]) + hi * t[:, None]
    m.put(fl, fc, n=0.06, emit=True)
    ember = (m.m > 0) & ~m.e & (m.Z < 5) & (m.rng.random(m.shape) > 0.8) & ((m.X - 8) ** 2 + (m.Y - 8) ** 2 < 20)
    m.put(ember, (226, 120, 34), n=0.05, emit=True, paint=True)


@prop("crate_built", rot=1, h=16)
def crate_built(m, r):
    rng = np.random.default_rng(18)
    for z0 in (0, 4, 8):
        t = 0.8 + 0.3 * rng.random()
        m.box(2, 2, z0, 14, 14, z0 + 3.5, tuple(np.array(ROUGH) * t), n=0.1, grain=0)
    m.cutbox(3, 3, 1, 13, 13, 12)
    m.box(3, 3, 1, 13, 13, 2, (50, 40, 32), n=0.05)
    m.box(1.5, 1.5, 11.5, 14.5, 14.5, 13, (118, 102, 80), n=0.1, grain=0)
    for x in (2, 13):
        for y in (2, 13):
            m.box(x, y, 0, x + 1, y + 1, 12, (90, 76, 60), n=0.06)
    m.put(B(m, 0, 0, 0, 16, 16, 14) & (m.m > 0) & (m.rng.random(m.shape) > 0.97), (54, 52, 50), n=0, paint=True)
    wear(m, 0.25, 5)


@prop("workbench_built", h=28)
def workbench_built(m, r):
    m.box(0, 4, 11, 16, 14, 13, ROUGH, n=0.1, grain=0)
    for x, y in ((1, 5), (13, 5), (1, 11), (13, 11)):
        m.cyl(x + 1, y + 1, 1.2, 0, 11, (86, 70, 54), n=0.08)
    m.box(1, 5, 4, 15, 13, 5, ROUGH, n=0.1, grain=0)
    m.box(2, 6, 13, 8, 8, 14, (140, 144, 144), n=0.04)                       # saw blade
    m.box(8, 6, 13, 10, 8, 15, (100, 60, 40), n=0)
    m.box(11, 9, 13, 12, 13, 14, (92, 64, 40), n=0)                          # hammer
    m.box(10, 12, 13, 13, 13, 15, (70, 70, 72), n=0)
    m.box(3, 10, 13, 7, 13, 14, (150, 140, 110), n=0.1)                      # nails pile
    wear(m, 0.25, 6)


@prop("bed_built", foot=(1, 2), h=16)
def bed_built(m, r):
    pal = (124, 104, 76)
    for y0 in (1, 10, 20, 29):
        m.box(1, y0, 0, 15, y0 + 2, 2, tuple(np.array(pal) * 0.8), n=0.08)
    for y0 in range(1, 31, 3):
        m.box(1, y0, 2, 15, y0 + 2, 3, pal, n=0.1, grain=0)
    m.rbox(2, 2, 3, 14, 30, 6, (112, 104, 82), r=1, n=0.06)                 # stained mattress
    m.stain((80, 64, 44), 0.6, 0.35, 0.56, 0.72, seed=2)
    m.rbox(3, 3, 6, 13, 7, 8, (130, 120, 96), r=1, n=0.06)
    m.box(2, 12, 6, 14, 27, 7, (64, 74, 62), n=0.08)                         # blanket
    m.box(2, 25, 6, 14, 27, 8, (64, 74, 62), n=0.08)
    wear(m, 0.2, 4)


@prop("table_built", rot=1, h=20)
def table_built(m, r):
    for y0 in (2, 6, 10):
        m.box(1, y0, 11, 15, y0 + 3.6, 12.5, tuple(np.array(ROUGH) * (0.85 + 0.05 * y0 / 4)), n=0.1, grain=0)
    for x in (3, 12):
        m.seg((x, 3, 0), (x, 13, 11), 0.8, (90, 76, 58))
        m.seg((x, 13, 0), (x, 3, 11), 0.8, (90, 76, 58))
    m.cyl(6, 8, 1.4, 12.5, 15, (120, 120, 114), n=0.05)                       # tin can
    wear(m, 0.25, 6)


@prop("chair_built", h=20)
def chair_built(m, r):
    m.box(4, 4, 7, 12, 12, 8.5, ROUGH, n=0.1, grain=0)
    for x, y in ((4, 4), (11, 4), (4, 11), (11, 11)):
        m.box(x, y, 0, x + 1, y + 1, 7, (90, 76, 58), n=0.06)
    m.box(4, 4, 8, 5, 5, 16, (90, 76, 58), n=0.06)
    m.box(11, 4, 8, 12, 5, 16, (90, 76, 58), n=0.06)
    m.box(4, 4, 13, 12, 5, 15.5, ROUGH, n=0.1, grain=0)
    m.box(4, 5, 3, 12, 6, 4, (90, 76, 58), n=0.06)
    wear(m, 0.25, 6)


@prop("trap_spike", rot=1, h=16)
def trap_spike(m, r):
    m.box(1, 1, 0, 15, 15, 1, (72, 58, 42), n=0.12)
    rng = np.random.default_rng(19)
    for x in (3, 6, 9, 12):
        for y in (3, 7, 11):
            bx, by = x + rng.uniform(-0.6, 0.6), y + rng.uniform(-0.6, 0.6)
            m.seg((bx, by, 0), (bx + 1.5, by + 1.5, 7 + rng.uniform(0, 2)), 0.7, (128, 108, 80), r1=0.3, n=0.08)
    wear(m, 0.2, 3)


@prop("trap_snare", rot=1, h=12)
def trap_snare(m, r):
    m.seg((4, 6, 0), (4, 6, 8), 0.7, (100, 84, 62))
    m.seg((4, 6, 7), (8, 9, 1), 0.4, (150, 140, 110))
    th = np.arctan2(m.Y - 10, m.X - 10)
    R = np.sqrt((m.X - 10) ** 2 + (m.Y - 10) ** 2)
    m.put((np.abs(R - 3) < 0.6) & (m.Z < 1), (150, 140, 110), n=0.05)
    m.box(9, 8, 0, 11, 10, 1, (120, 60, 40), n=0.05)                          # bait


@prop("farm_plot", rot=1, h=8)
def farm_plot(m, r):
    m.box(1, 1, 0, 15, 15, 2, (56, 42, 30), n=0.12)
    m.put(B(m, 1, 1, 1, 15, 15, 2) & (np.floor(m.Y) % 4 == 1), (44, 34, 26), n=0.08, paint=True)
    m.put(B(m, 1, 1, 1, 15, 15, 2) & (np.floor(m.Y) % 4 == 3), (74, 58, 42), n=0.08, paint=True)
    for (x0, y0, x1, y1) in ((0, 0, 16, 1), (0, 15, 16, 16), (0, 0, 1, 16), (15, 0, 16, 16)):
        m.box(x0, y0, 0, x1, y1, 2.5, ROUGH, n=0.1)
    wear(m, 0.15, 2)


# ---- crops (stand on the farm plot: base at z = 2) ---------------------------------------
CROPS = ("tomato", "potato", "cabbage", "carrot", "corn", "strawberry")
SPOTS = [(4.5, 4.5), (11.5, 4.5), (4.5, 11.5), (11.5, 11.5)]
DEAD = [(96, 84, 50), (80, 66, 44), (70, 60, 46), (110, 96, 64)]


def plant(m, kind, stage, x, y, rng):
    z0 = 2
    g = [(70, 92, 46), (58, 80, 40), (84, 100, 52)]
    if stage == 3:
        g = DEAD
    if stage == 0:
        m.seg((x, y, z0), (x, y, z0 + 2), 0.5, g[0])
        m.box(np.floor(x) - 1, np.floor(y), z0 + 2, np.floor(x) + 2, np.floor(y) + 1, z0 + 3, g[2], n=0.05)
        return
    s = 0.55 if stage == 1 else 1.0
    if kind == "corn":
        H = (12 if stage == 1 else 26) if stage != 3 else 18
        m.seg((x, y, z0), (x + (2 if stage == 3 else 0), y, z0 + H), 0.7, g[0])
        for k in range(3 if stage == 1 else 5):
            zz = z0 + 3 + k * H / 6
            a = rng.uniform(0, 2 * np.pi)
            m.seg((x, y, zz), (x + np.cos(a) * 4 * s, y + np.sin(a) * 4 * s, zz + (2 if stage != 3 else -2)), 0.5, g[k % 3])
        if stage == 2:
            m.ell(x + 0.8, y, z0 + 14, 0.9, 0.9, 2.2, (170, 150, 80), n=0.08)
            m.box(np.floor(x), np.floor(y), z0 + H, np.floor(x) + 1, np.floor(y) + 1, z0 + H + 2, (150, 126, 70), n=0)
        return
    if kind == "cabbage":
        m.ell(x, y, z0 + 2.2 * s, 3.4 * s, 3.4 * s, 2.4 * s, g[1], n=0.1)
        if stage == 2:
            m.ell(x, y, z0 + 2.6, 2.2, 2.2, 2.0, (140, 156, 104), n=0.06)
        if stage == 3:
            m.ell(x, y, z0 + 1.6, 2.6, 2.6, 1.4, (86, 70, 50), n=0.12)
        return
    if kind == "strawberry":
        for k in range(6):
            a = k / 6 * 2 * np.pi
            m.ell(x + np.cos(a) * 2 * s, y + np.sin(a) * 2 * s, z0 + 1.2, 1.4 * s + 0.6, 1.4 * s + 0.6, 0.9, g[k % 3], n=0.08)
        if stage == 2:
            for k in range(4):
                a = rng.uniform(0, 2 * np.pi)
                m.box(np.floor(x + np.cos(a) * 3), np.floor(y + np.sin(a) * 3), z0, np.floor(x + np.cos(a) * 3) + 1, np.floor(y + np.sin(a) * 3) + 1, z0 + 1, (150, 44, 40), n=0.05)
        if stage == 3:
            m.box(np.floor(x), np.floor(y + 2), z0, np.floor(x) + 1, np.floor(y + 2) + 1, z0 + 1, (70, 36, 34), n=0)
        return
    if kind == "carrot":
        for k in range(5):
            a = k / 5 * 2 * np.pi
            m.seg((x, y, z0), (x + np.cos(a) * 1.8 * s, y + np.sin(a) * 1.8 * s, z0 + 6 * s if stage != 3 else z0 + 2), 0.5, g[k % 3])
        if stage >= 2:
            m.box(np.floor(x), np.floor(y), z0 - 0.5, np.floor(x) + 1, np.floor(y) + 1, z0 + 1, (176, 96, 44) if stage == 2 else (100, 66, 40), n=0.05)
        return
    if kind == "potato":
        for k in range(5):
            a = k / 5 * 2 * np.pi
            m.ell(x + np.cos(a) * 1.8 * s, y + np.sin(a) * 1.8 * s, z0 + 3 * s, 2 * s + 0.5, 2 * s + 0.5, 1.8 * s + 0.4, g[k % 3], n=0.1)
        if stage == 2:
            for k in range(3):
                a = rng.uniform(0, 2 * np.pi)
                m.box(np.floor(x + np.cos(a) * 2), np.floor(y + np.sin(a) * 2), z0 + 5, np.floor(x + np.cos(a) * 2) + 1, np.floor(y + np.sin(a) * 2) + 1, z0 + 6, (176, 170, 150), n=0)
        return
    # tomato: staked vine
    H = 7 if stage == 1 else 15
    m.seg((x + 1.5, y, z0), (x + 1.5, y, z0 + H + 2), 0.4, (120, 100, 70))
    for k in range(4 if stage == 1 else 8):
        zz = z0 + 1 + k * H / (4 if stage == 1 else 8)
        a = rng.uniform(0, 2 * np.pi)
        m.ell(x + np.cos(a) * 1.6, y + np.sin(a) * 1.6, zz, 1.8, 1.8, 1.3, g[k % 3], n=0.1)
    if stage == 2:
        for k in range(5):
            a = rng.uniform(0, 2 * np.pi)
            zz = z0 + 3 + rng.uniform(0, H - 4)
            m.ell(x + np.cos(a) * 2.2, y + np.sin(a) * 2.2, zz, 1.0, 1.0, 1.0, (150, 48, 38), n=0.06)
    if stage == 3:
        m.ell(x + 1, y + 1, z0 + 1, 1.0, 1.0, 0.8, (80, 40, 30), n=0.06)


def make_crop(kind, stage):
    def fn(m, r):
        rng = np.random.default_rng(hash((kind, stage)) % 1000 + 3)
        rng = np.random.default_rng(CROPS.index(kind) * 10 + stage)
        spots = SPOTS if kind != "corn" else [(5, 5), (11, 11), (5, 11), (11, 5)]
        for x, y in spots:
            plant(m, kind, stage, x + rng.uniform(-0.5, 0.5), y + rng.uniform(-0.5, 0.5), rng)
        if stage == 3:
            m.stain((60, 50, 40), 0.5, 0.4, 0.55, 0.7)
    return fn


for _k in CROPS:
    for _s in range(4):
        PROPS["crop_%s_%d" % (_k, _s)] = (make_crop(_k, _s), 1, (1, 1), 34 if _k == "corn" else 22, 4)


# props that stand against a wall: their back (-y in r0) is pushed to y = 1,
# just clear of a wall centred on the tile's north edge (half thickness 1 voxel)
WALL_PROPS = {"fridge", "stove", "kitchen_counter", "kitchen_sink", "cupboard", "wardrobe", "dresser",
              "nightstand", "bookshelf", "tv_stand", "desk", "toilet", "bathroom_sink", "washing_machine",
              "shelf_store", "shelf_store_empty", "fridge_display", "metal_locker", "filing_cabinet",
              "office_desk", "medical_cabinet", "gun_rack", "workbench", "toolbox_cabinet", "shelf_metal",
              "workbench_built", "sofa", "armchair", "bed_single", "bed_double", "hospital_bed", "jail_bed",
              "bed_built", "shoe_shelf"}


def push_back(m, target=1):
    occ = (m.m > 0).any(axis=(0, 2))
    ys = np.nonzero(occ)[0]
    if len(ys) == 0:
        return
    dy = (target - m.org[1]) * R - ys[0]
    if dy >= 0:
        return
    for a in (m.m, m.c, m.e):
        a[:, :dy] = a[:, -dy:]
        a[:, dy:] = 0


# ======================================================================================
def build_props():
    items = []
    meta = {}
    for idx, (name, (fn, rot, foot, h, pad)) in enumerate(PROPS.items()):
        fx, fy = foot
        m = Model(-pad, -pad, 0, 16 * fx + pad, 16 * fy + pad, h, seed=1000 + idx)
        fn(m, 0)
        if name in WALL_PROPS:
            push_back(m)
        frames = []
        for r in range(rot):
            mm = rot90(m, r, fx, fy) if r else m
            spr = trim(render(mm, outline="full"))
            ft = (fx, fy) if r % 2 == 0 else (fy, fx)
            items.append(((name, r), spr.rgba))
            frames.append((spr.anchor, ft, spr.rgba.shape))
        meta[name] = {"rotations": rot, "frames": frames}
    return items, meta
