"""Prop voxel models added in v0.3 (asset contract section 2.4).

Street fillers, construction sites, survivor camps, military bases and safe
zones. Registered after every earlier prop (including the crops) so the
per-prop noise seeds of existing models stay unchanged. Same conventions as
env_props: r0 front faces world +y, footprint x in [0, 16*fx), y in [0, 16*fy).
"""
import numpy as np

from env_kit import fbm3
from env_props import B, BK, CH, RU, WD, prop, wear

OLIVE, OLIVE_D, OLIVE_L = (84, 88, 58), (58, 62, 42), (112, 114, 80)
SAND = (152, 138, 100)
CONC = (140, 136, 128)
CANVAS = (118, 112, 86)


def _jit(col, t):
    return tuple(np.clip(np.array(col, float) * t, 0, 255))


def stencil(m, x0, y0, z0, x1, y1, z1, col=(186, 180, 150)):
    """Painted stencil bars on an existing face (no new voxels)."""
    m.put(B(m, x0, y0, z0, x1, y1, z1) & (np.floor(m.X) % 2 == 0), col, n=0.04, paint=True)


# ======================================================================================
# military / checkpoints
# ======================================================================================
@prop("sandbags", h=16)
def sandbags(m, r):
    rng = np.random.default_rng(31)
    for row, z in enumerate((0, 3.3, 6.6, 9.9)):
        x = -1.6 if row % 2 == 0 else 1.1
        while x < 17:
            m.ell(x + 2.7, 8 + rng.uniform(-0.4, 0.4), z + 1.75, 2.95, 4.4 - row * 0.25, 1.85,
                  _jit(SAND, 0.82 + 0.28 * rng.random()), n=0.08)
            x += 5.4
    m.put(B(m, -2, 0, 0, 18, 16, 14) & (m.m > 0) & (m.rng.random(m.shape) > 0.94), (118, 104, 74), n=0.04, paint=True)
    m.stain((96, 90, 64), 0.5, 0.3, 0.6, 0.78, zmax=5)
    wear(m, 0.2, 6)


@prop("concrete_barrier", foot=(2, 1), h=16)
def concrete_barrier(m, r):
    X, Y, Z = m.X, m.Y, m.Z
    hw = np.where(Z < 3, 5.2, np.where(Z < 6, 5.2 - (Z - 3) * 0.85, 2.6 - (Z - 6) * 0.06))
    body = (np.abs(Y - 8) < hw) & (Z < 13) & (X > 0.5) & (X < 31.5)
    m.put(body, CONC, n=0.05)
    m.put(body & (Z > 9) & (Z < 11.5) & (np.floor((X + Z) / 3) % 2 == 0), (178, 150, 58), n=0.05, paint=True)
    m.cutbox(13, 0, 0, 19, 16, 1.6)
    m.box(15.5, 7, 13, 16.5, 9, 14, CH, n=0)
    m.stain((86, 82, 76), 0.6, 0.3, 0.6, 0.78)
    m.cutbox(26, 4, 10, 32, 12, 14)                                               # chipped corner
    wear(m, 0.25, 8, 0.18)


@prop("tank_trap", rot=1, h=20, pad=2)
def tank_trap(m, r):
    c = (74, 70, 64)
    m.seg((1, 1, 0.5), (15, 15, 15), 1.3, c, n=0.06)
    m.seg((15, 1, 0.5), (1, 15, 15), 1.3, c, n=0.06)
    m.seg((8, -1, 14), (8, 17, 1), 1.3, (82, 76, 68), n=0.06)
    m.stain(RU, 0.8, 0.3, 0.55, 0.72)
    wear(m, 0.2, 6)


@prop("razor_wire", h=12)
def razor_wire(m, r):
    X, Y, Z = m.X, m.Y, m.Z
    a = X * 0.9
    for ph in (0.0, 1.9):
        cy, cz = 8 + 4.2 * np.cos(a + ph), 5.5 + 4.2 * np.sin(a + ph)
        m.put((np.abs(Y - cy) < 0.7) & (np.abs(Z - cz) < 0.7), (128, 130, 128), n=0.1)
    for x in (2, 13):
        m.box(x, 7.4, 0, x + 1, 8.6, 10, (70, 60, 50), n=0.05)
    m.stain(RU, 0.7, 0.35, 0.55, 0.75)


@prop("ammo_crate", h=12)
def ammo_crate(m, r):
    m.rbox(2, 4, 0, 14, 12, 8, OLIVE, r=0.7, n=0.04)
    m.box(1.6, 3.6, 7.5, 14.4, 12.4, 8.6, OLIVE_D, n=0.03)
    m.box(6, 7, 8.5, 10, 9, 9.5, BK, n=0)                                          # handle
    m.box(4, 11.5, 3, 12, 12.2, 6, (176, 168, 120), n=0, paint=True)
    stencil(m, 4.5, 11.5, 3.5, 11.5, 12.2, 5.5, (60, 58, 40))
    m.box(13.2, 6, 3, 14.4, 10, 6, CH, n=0)                                        # latch
    wear(m, 0.2, 4)


@prop("military_crate", foot=(2, 1), h=16)
def military_crate(m, r):
    c = (92, 98, 66)
    m.box(1, 2, 0, 31, 14, 11, c, n=0.06, grain=0)
    for x0 in (1, 10, 21, 30):
        m.box(x0, 1.6, 0, x0 + 1, 14.4, 11.2, OLIVE_D, n=0.04)
    m.box(1, 2, 10.6, 31, 14, 11.6, _jit(c, 0.9), n=0.06, grain=0)
    stencil(m, 12, 13.5, 3, 20, 14.2, 8, (186, 178, 136))
    m.box(4, 13.5, 4, 7, 14.2, 7, (186, 178, 136), n=0, paint=True)
    m.box(25, 13.5, 4, 28, 14.2, 7, (186, 178, 136), n=0, paint=True)
    for x0 in (5, 25):
        m.box(x0, 14, 5, x0 + 2, 15, 6, BK, n=0)                                  # rope handles
    m.stain((70, 62, 44), 0.5, 0.35, 0.6, 0.78)
    wear(m, 0.22, 6)


@prop("tent_army", foot=(2, 2), h=32, pad=2)
def tent_army(m, r):
    X, Y, Z = m.X, m.Y, m.Z
    roof = np.minimum(25.0, 8 + (15 - np.abs(X - 16)) * 1.15)
    solid = (X > 1) & (X < 31) & (Y > 1) & (Y < 31) & (Z < roof)
    inner = (X > 2.3) & (X < 29.7) & (Y > 2.3) & (Y < 29.7) & (Z < roof - 1.3)
    shell = solid & ~inner
    m.put(shell, lambda x, y, z: np.array(OLIVE)[None] * (0.86 + 0.24 * fbm3(x, y, z, 0.2, 2, 5))[:, None], n=0.05)
    m.put(shell & (np.abs(X - 16) < 0.9), OLIVE_D, n=0.03, paint=True)
    for y0 in (8, 16, 24):
        m.put(shell & (np.abs(Y - y0) < 0.6), _jit(OLIVE, 0.82), n=0.03, paint=True)
    m.box(2.3, 2.3, 0, 29.7, 29.7, 0.8, (50, 52, 40), n=0.06)                          # ground sheet
    m.cut((Y > 28) & (np.abs(X - 16) * 1.3 + Z < 15))                                  # open door
    m.put(B(m, 9, 28.5, 0, 23, 30, 20) & (np.abs(X - 16) * 1.3 + Z >= 15) & (np.abs(X - 16) * 1.3 + Z < 17.5)
          & (m.m > 0), OLIVE_D, n=0.04, paint=True)
    for x in (0.5, 31.5):
        for y in (3, 29):
            m.seg((x + (1 if x < 16 else -1) * -1.5, y, 0), (16 + (x - 16) * 0.75, y, 12), 0.5, (150, 140, 110))
    m.stain((80, 74, 56), 0.5, 0.3, 0.6, 0.78, zmax=8)
    wear(m, 0.2, 8)


@prop("tent_camp", foot=(2, 2), h=28, pad=2)
def tent_camp(m, r):
    X, Y, Z = m.X - 16, m.Y - 16, m.Z
    R = np.sqrt(X ** 2 + (Y * 1.05) ** 2 + (Z * 1.25) ** 2)
    dome = (R < 14) & (R > 12.8) & (Z > 0)
    m.put(dome, (62, 96, 120), n=0.05)
    band = dome & (Z < 6)
    m.put(band, (176, 100, 48), n=0.05, paint=True)
    for ph in (np.pi / 4, -np.pi / 4):
        arc = dome & (np.abs(np.cos(ph) * X + np.sin(ph) * Y) < 0.8)
        m.put(arc, (50, 52, 56), n=0.02, paint=True)
    m.cut((np.abs(X) < 4.5) & (Y > 6) & (Z < 9 - np.abs(X) * 0.6))                     # door
    m.box(11, 30, 0, 21, 33, 0.8, (90, 80, 62), n=0.1)                         # mat
    m.ell(23, 26, 1.5, 2.6, 1.8, 1.6, (104, 60, 44), n=0.06)                            # stuff sack
    m.stain((70, 70, 60), 0.4, 0.3, 0.6, 0.78)
    wear(m, 0.18, 6)


@prop("cot", foot=(1, 2), h=12)
def cot(m, r):
    fr = (64, 68, 52)
    for x in (2.5, 13.5):
        m.box(x - 0.6, 2, 6, x + 0.6, 30, 7, fr, n=0.03)
    for y in (3, 16, 29):
        m.seg((2.5, y, 0), (13.5, y, 6), 0.45, fr)
        m.seg((13.5, y, 0), (2.5, y, 6), 0.45, fr)
    m.box(2, 2, 6, 14, 30, 8, CANVAS, n=0.06)
    m.box(4, 23, 8, 12, 29, 10, (132, 128, 108), n=0.05)                              # pillow
    m.box(2, 6, 8, 14, 20, 9, OLIVE_L, n=0.06)                                   # blanket
    wear(m, 0.2, 4)


@prop("watchtower", rot=1, foot=(2, 2), h=104, pad=4)
def watchtower(m, r):
    w = (96, 72, 50)
    for x, y in ((3, 3), (29, 3), (3, 29), (29, 29)):
        tx, ty = 16 + (x - 16) * 0.82, 16 + (y - 16) * 0.82
        m.seg((x, y, 0), (tx, ty, 64), 1.1, w, n=0.06)
    for z0, z1 in ((4, 28), (28, 52)):
        s0, s1 = 1 - z0 / 64 * 0.18, 1 - z1 / 64 * 0.18
        for a, b in (((3, 3), (29, 3)), ((3, 29), (29, 29)), ((3, 3), (3, 29)), ((29, 3), (29, 29))):
            p0 = (16 + (a[0] - 16) * s0, 16 + (a[1] - 16) * s0, z0)
            p1 = (16 + (b[0] - 16) * s1, 16 + (b[1] - 16) * s1, z1)
            m.seg(p0, p1, 0.55, (84, 62, 44))
    m.box(1, 1, 64, 31, 31, 66, (110, 84, 58), n=0.08, grain=0)                         # platform
    for (x0, y0, x1, y1) in ((1, 1, 31, 2), (1, 30, 31, 31), (1, 1, 2, 31), (30, 1, 31, 31)):
        m.box(x0, y0, 66, x1, y1, 76, (104, 80, 56), n=0.08, grain=2)                    # parapet
    for x, y in ((2, 2), (29, 2), (2, 29), (29, 29)):
        m.box(x, y, 66, x + 1, y + 1, 92, (84, 62, 44), n=0.05)
    X, Y, Z = m.X, m.Y, m.Z
    d = np.maximum(np.abs(X - 16), np.abs(Y - 16))
    m.put((d < 18) & (Z > 92) & (Z < 94 + (18 - d) * 0.42), (82, 86, 80), n=0.06)
    m.box(6, 2.2, 72, 26, 3, 76, OLIVE, n=0.05)                                         # sandbag lip
    m.cyl(22, 22, 2, 76, 80, (40, 40, 40), n=0)                                         # searchlight
    m.box(20.5, 23, 79, 23.5, 25, 82, (210, 206, 170), n=0, emit=True)
    for z in range(6, 64, 6):
        m.box(14, 31, z, 18, 32, z + 1, (90, 68, 48), n=0.05)                           # ladder rungs
    m.box(13.5, 31, 0, 14.2, 32, 66, (84, 62, 44), n=0)
    m.box(17.8, 31, 0, 18.5, 32, 66, (84, 62, 44), n=0)
    m.stain((60, 50, 40), 0.5, 0.3, 0.6, 0.78, zmax=20)
    wear(m, 0.2, 14)


@prop("flag_pole", rot=1, h=100, pad=14)
def flag_pole(m, r):
    m.box(5, 5, 0, 11, 11, 2, CONC, n=0.05)
    m.cyl(8, 8, 0.8, 2, 96, (150, 152, 150), n=0.03)
    m.ell(8, 8, 96.5, 1.2, 1.2, 1.2, (170, 150, 70), n=0)
    X, Y, Z = m.X, m.Y, m.Z
    wave = 1.4 * np.sin((X - 8) * 0.35)
    flag = (X > 8.6) & (X < 26) & (Z > 76 + wave) & (Z < 90 + wave) & (np.abs(Y - 8 - wave * 0.6) < 0.85)
    flag &= ~((X > 21) & (fbm3(X, Y, Z, 0.4, 2, 7) > 0.55))                              # torn end
    m.put(flag, (78, 86, 60), n=0.06)
    m.put(flag & (Z > 81 + wave) & (Z < 85 + wave) & (X > 12) & (X < 21), (170, 160, 120), n=0.04, paint=True)
    m.cylx(8, 2, 0.5, 4, 12, (120, 120, 118))


@prop("radio_mast", rot=1, h=110, pad=10)
def radio_mast(m, r):
    st = (150, 150, 146)
    for a in (0.0, 2.094, 4.189):
        x0, y0 = 8 + np.cos(a) * 4, 8 + np.sin(a) * 4
        m.seg((x0, y0, 0), (8 + np.cos(a) * 1, 8 + np.sin(a) * 1, 100), 0.7, st)
    for z in range(6, 100, 8):
        k = 1 - z / 100 * 0.75
        for a, b in ((0.0, 2.094), (2.094, 4.189), (4.189, 0.0)):
            m.seg((8 + np.cos(a) * 4 * k, 8 + np.sin(a) * 4 * k, z), (8 + np.cos(b) * 4 * k, 8 + np.sin(b) * 4 * k, z + 4), 0.5, st)
    m.box(4, 4, 0, 12, 12, 2, CONC, n=0.05)
    m.cyl(8, 8, 0.6, 100, 108, (180, 60, 40), n=0, emit=True)
    for z in (40, 70):
        m.cyl(8, 8, 0.9, z, z + 1.5, (200, 70, 50), n=0, emit=True)
    m.box(10, 9, 30, 14, 10, 38, (220, 220, 210), n=0.03)                                # dish panel


@prop("water_tank", rot=1, foot=(2, 2), h=64, pad=1)
def water_tank(m, r):
    st = (96, 98, 96)
    for x, y in ((6, 6), (26, 6), (6, 26), (26, 26)):
        m.box(x - 1, y - 1, 0, x + 1, y + 1, 30, st, n=0.04)
    m.seg((6, 6, 4), (26, 6, 28), 0.4, st)
    m.seg((26, 6, 4), (6, 6, 28), 0.4, st)
    m.seg((6, 26, 4), (6, 6, 28), 0.4, st)
    m.box(3, 3, 29, 29, 29, 31, (80, 82, 80), n=0.04)
    m.cyl(16, 16, 12.5, 31, 56, (140, 146, 150), n=0.04)
    m.put((((m.X - 16) ** 2 + (m.Y - 16) ** 2) < 12.6 ** 2) & (np.floor(m.Z) % 6 == 0) & (m.Z > 31) & (m.Z < 56),
          (118, 124, 128), n=0.03, paint=True)
    m.put((((m.X - 16) ** 2 + (m.Y - 16) ** 2) < 13 ** 2) & (m.Z > 55) & (m.Z < 62 - np.sqrt((m.X - 16) ** 2 + (m.Y - 16) ** 2) * 0.45),
          (120, 126, 130), n=0.04)
    m.stain(RU, 0.7, 0.3, 0.58, 0.76)
    wear(m, 0.2, 12)


@prop("supply_crate", rot=1, h=16)
def supply_crate(m, r):
    c = (64, 92, 120)
    m.rbox(2, 2, 0, 14, 14, 11, c, r=0.8, n=0.04)
    m.box(2, 2, 10.4, 14, 14, 11.4, (52, 76, 100), n=0.03)
    for y0 in (5, 10):
        m.box(1.6, y0, 0, 14.4, y0 + 1, 11.8, (196, 190, 170), n=0.03)                   # straps
    m.box(5, 13.4, 4, 11, 14.2, 8, (196, 190, 170), n=0, paint=True)
    m.box(7.5, 13.4, 4.5, 8.5, 14.2, 7.5, c, n=0, paint=True)
    m.box(6, 13.4, 5.5, 10, 14.2, 6.5, c, n=0, paint=True)
    m.box(4, 3, 11, 12, 6, 12, (170, 166, 150), n=0.05)                                  # parachute cloth
    wear(m, 0.15, 4)


# ======================================================================================
# construction / street fillers
# ======================================================================================
@prop("scaffold", foot=(2, 1), h=60, pad=1)
def scaffold(m, r):
    st = (134, 136, 132)
    for x in (1.5, 15.5, 29.5):
        for y in (2.5, 13.5):
            m.cyl(x, y, 0.55, 0, 56, st, n=0.03)
    for z in (18, 37, 55):
        for y in (2.5, 13.5):
            m.cylx(y, z, 0.5, 0.5, 31.5, st)
        m.box(1, 3.4, z - 1.6, 31, 12.6, z - 0.6, (124, 98, 66), n=0.08, grain=0)       # planks
    for x0, x1 in ((1.5, 15.5), (15.5, 29.5)):
        m.seg((x0, 13.5, 1), (x1, 13.5, 18), 0.4, st)
        m.seg((x1, 13.5, 19), (x0, 13.5, 36), 0.4, st)
    m.box(4, 4, 19, 10, 9, 23, (150, 140, 120), n=0.08)                                  # cement bags
    m.box(20, 5, 38, 24, 9, 41, (110, 58, 40), n=0.06)                                   # bricks
    m.box(0.5, 2, 0, 31.5, 3, 1, (176, 150, 54), n=0.04)
    m.stain(RU, 0.4, 0.4, 0.62, 0.78)
    wear(m, 0.15, 6)


@prop("pipe_stack", foot=(2, 1), h=12)
def pipe_stack(m, r):
    col = (110, 112, 108)
    for i, (y, z) in enumerate(((3.5, 2.5), (8, 2.5), (12.5, 2.5), (5.75, 6.4), (10.25, 6.4), (8, 10.3))):
        x0, x1 = 1 + i % 2, 31 - (i % 3)
        m.cylx(y, z, 2.2, x0, x1, _jit(col, 0.9 + 0.05 * i), n=0.04)
        m.put(((m.Y - y) ** 2 + (m.Z - z) ** 2 < 1.4 ** 2) & ((m.X < x0 + 1) | (m.X > x1 - 1)), (36, 36, 36), n=0, paint=True)
    m.box(4, 1, 0, 6, 15, 1.2, WD, n=0.06)
    m.box(26, 1, 0, 28, 15, 1.2, WD, n=0.06)
    m.stain(RU, 0.8, 0.3, 0.55, 0.72)


@prop("brick_pile", rot=1, h=12)
def brick_pile(m, r):
    rng = np.random.default_rng(33)
    for z in range(0, 9, 2):
        for i in range(6 - z // 2):
            x, y = rng.uniform(2, 11), rng.uniform(2, 11)
            if rng.random() < 0.5:
                m.box(x, y, z, x + 4, y + 2, z + 2, _jit((128, 62, 44), 0.8 + 0.3 * rng.random()), n=0.06)
            else:
                m.box(x, y, z, x + 2, y + 4, z + 2, _jit((128, 62, 44), 0.8 + 0.3 * rng.random()), n=0.06)
    m.put(B(m, 0, 0, 0, 16, 16, 12) & (m.m > 0) & (m.rng.random(m.shape) > 0.9), (150, 140, 120), n=0.04, paint=True)


@prop("rubble", rot=1, h=12, pad=1)
def rubble(m, r):
    rng = np.random.default_rng(37)
    for i in range(14):
        cx, cy = rng.uniform(2, 14), rng.uniform(2, 14)
        rr = rng.uniform(1.4, 3.2)
        cz = rng.uniform(0, 3.2) + (4.5 - np.hypot(cx - 8, cy - 8) * 0.5)
        c = CONC if rng.random() < 0.65 else (126, 64, 46)
        m.ell(cx, cy, max(cz, 1), rr, rr * rng.uniform(0.6, 1.2), rr * 0.7, _jit(c, 0.75 + 0.35 * rng.random()), n=0.08)
    for i in range(3):
        x0, y0 = rng.uniform(1, 12), rng.uniform(1, 12)
        m.seg((x0, y0, 2), (x0 + rng.uniform(-4, 4), y0 + rng.uniform(2, 5), 6), 0.35, RU)  # rebar
    m.put(B(m, -1, -1, 0, 17, 17, 1) & (m.rng.random(m.shape) > 0.6), (110, 106, 98), n=0.1)
    wear(m, 0.2, 6)


@prop("barricade_wood", h=28)
def barricade_wood(m, r):
    w = (116, 90, 62)
    m.seg((1, 8, 1), (15, 8, 22), 0.9, w, n=0.08)
    m.seg((15, 8, 1), (1, 8, 22), 0.9, _jit(w, 0.9), n=0.08)
    for z, t in ((7, 0.95), (13, 1.05), (19, 0.9)):
        m.box(-0.5, 8.9, z, 16.5, 10.4, z + 3, _jit(w, t), n=0.08, grain=0)
    for x in (1, 14):
        for z in (8.5, 14.5, 20.5):
            m.box(x, 10.4, z, x + 1, 10.9, z + 1, (60, 60, 60), n=0)
    m.box(4, 10.4, 14, 11, 10.9, 15, (150, 40, 34), n=0.05, paint=False)                 # spray mark
    wear(m, 0.25, 6, 0.18)


@prop("portable_toilet", h=48)
def portable_toilet(m, r):
    c = (60, 100, 126)
    m.rbox(2, 2, 0, 14, 14, 36, c, r=1, n=0.04)
    m.put(B(m, 2, 2, 35.5, 14, 14, 40) & (m.Z < 40 - np.sqrt((m.X - 8) ** 2 + (m.Y - 8) ** 2) * 0.45), (212, 210, 200), n=0.03)
    m.box(3, 13.6, 2, 13, 14.4, 33, (52, 88, 112), n=0.04)                               # door
    m.box(10.5, 14, 16, 12, 15, 18, CH, n=0)
    m.box(5, 13.8, 28, 9, 14.6, 30, (180, 60, 40), n=0, paint=True)                      # occupied tag
    for y0 in range(4, 13, 2):
        m.box(1.6, y0, 32, 2.2, y0 + 1, 34, (30, 40, 46), n=0, paint=True)               # vents
    wear(m, 0.22, 10)


@prop("cement_mixer", rot=4, h=28)
def cement_mixer(m, r):
    m.box(2, 5, 0, 14, 11, 2, (60, 60, 60), n=0.04)
    for x in (3, 13):
        m.cyly(x, 2, 2, 3, 13, BK, n=0.04)
    m.box(4, 7, 2, 6, 9, 14, (150, 118, 46), n=0.04)
    X, Y, Z = m.X - 9, m.Y - 8, m.Z - 15
    u = (X + Z) * 0.707
    v = (Z - X) * 0.707
    drum = (Y ** 2 + v ** 2 < (5.2 - np.abs(u) * 0.35) ** 2) & (np.abs(u) < 6)
    m.put(drum, (176, 140, 52), n=0.05)
    m.put(drum & (np.floor(u * 1.5) % 3 == 0), (150, 116, 40), n=0.04, paint=True)
    m.stain((140, 136, 128), 0.7, 0.4, 0.55, 0.72)
    wear(m, 0.2, 6)


@prop("market_stall", foot=(2, 1), h=40, pad=1)
def market_stall(m, r):
    w = (110, 84, 58)
    m.box(1, 6, 10, 31, 15, 12, w, n=0.08, grain=0)
    for x in (1.5, 29.5):
        for y in (1.5, 13.5):
            m.box(x, y, 0, x + 1.2, y + 1.2, 32, (92, 70, 50), n=0.05)
    rng = np.random.default_rng(41)
    for x0 in range(2, 30, 4):
        col = [(150, 70, 40), (170, 140, 60), (90, 120, 60), (130, 60, 70)][int(rng.integers(0, 4))]
        m.ell(x0 + 2, 10, 13, 1.9, 3.2, 1.6, col, n=0.08)                                # produce / goods
    m.box(2, 3, 2, 30, 6, 4, (120, 96, 66), n=0.08)
    X, Z = m.X, m.Z
    aw = B(m, 0, 0, 30, 32, 16, 36) & (Z < 34 + (m.Y - 8) * 0.2)
    m.put(aw, lambda x, y, z: np.where((np.floor(x / 4) % 2 == 0)[:, None], np.array([[176, 168, 150]]), np.array([[150, 60, 48]])), n=0.04)
    m.cut(B(m, 0, 15, 0, 32, 17, 31.5) & (np.sin(X * 1.6) > 0.3) & (Z < 31))
    m.stain((70, 64, 52), 0.5, 0.35, 0.6, 0.78)
    wear(m, 0.2, 8)


@prop("newsstand", foot=(2, 1), h=48)
def newsstand(m, r):
    g = (58, 84, 70)
    m.box(1, 1, 0, 31, 14, 34, g, n=0.04)
    m.box(0, 0, 34, 32, 16, 37, _jit(g, 0.8), n=0.04)
    m.cutbox(3, 12, 12, 29, 15, 30)                                                       # service window
    m.box(3, 12, 12, 29, 15.5, 13.5, (120, 100, 70), n=0.06)                              # counter
    rng = np.random.default_rng(43)
    for x0 in range(4, 28, 3):
        m.box(x0, 4, 13.5, x0 + 2.4, 11, 14.5 + rng.uniform(0, 3), [(170, 160, 140), (150, 60, 48), (70, 90, 120)][x0 % 3], n=0.05)
    m.cutbox(10, 12, 20, 16, 15, 30)
    m.box(1.6, 14, 2, 30.4, 15, 11, (150, 140, 112), n=0.08, paint=False)                 # poster panel
    m.box(4, 14.6, 4, 14, 15.2, 10, (140, 70, 50), n=0.06)
    m.box(18, 14.6, 4, 28, 15.2, 10, (70, 96, 120), n=0.06)
    m.box(0, 15, 30, 32, 17, 31, (150, 60, 48), n=0.05)                                   # awning lip
    m.stain((70, 84, 46), 0.4, 0.3, 0.62, 0.78)
    wear(m, 0.22, 10)


@prop("shopping_cart", h=20)
def shopping_cart(m, r):
    st = (150, 152, 150)
    X, Y, Z = m.X, m.Y, m.Z
    basket = B(m, 3, 2, 6, 13, 13, 15)
    shell = basket & ~B(m, 3.7, 2.7, 6.7, 12.3, 12.3, 16)
    grid = (np.floor(X) % 2 == 0) | (np.floor(Z) % 3 == 0) | (np.floor(Y) % 2 == 0)
    m.put(shell & grid, st, n=0.04)
    m.cylx(14.5, 15, 0.6, 2, 14, (176, 54, 40))
    m.seg((3.5, 13.5, 15), (3.5, 14.5, 15), 0.5, st)
    m.seg((12.5, 13.5, 15), (12.5, 14.5, 15), 0.5, st)
    for x in (4, 12):
        for y in (3, 12):
            m.seg((x, y, 6), (x, y, 1.5), 0.4, st)
            m.cyly(x, 1.2, 1.2, y - 0.6, y + 0.6, BK, n=0)
    m.ell(8, 7, 8, 3, 3, 2, (150, 130, 80), n=0.08)                                       # junk in basket
    m.stain(RU, 0.4, 0.4, 0.6, 0.78)


@prop("burn_barrel", rot=1, h=24)
def burn_barrel(m, r):
    m.cyl(8, 8, 5.2, 0, 15, (70, 62, 54), n=0.06)
    m.cut(((m.X - 8) ** 2 + (m.Y - 8) ** 2 < 4.3 ** 2) & (m.Z > 12))
    for z in (4, 9):
        m.put((((m.X - 8) ** 2 + (m.Y - 8) ** 2) < 5.4 ** 2) & (np.abs(m.Z - z) < 0.6), (56, 50, 44), n=0.04)
    for a in (0.6, 2.2, 3.8, 5.4):
        m.cut((np.abs(m.X - 8 - np.cos(a) * 5) < 1.0) & (np.abs(m.Y - 8 - np.sin(a) * 5) < 1.0) & (np.abs(m.Z - 6) < 1.2))
    X, Y, Z = m.X - 8, m.Y - 8, m.Z
    n = fbm3(m.X, m.Y, m.Z, 0.45, 2, 11)
    R = 3.6 * np.clip(1 - (Z - 12) / 10, 0, 1)
    fl = (X ** 2 + Y ** 2 < (R + (n - 0.5) * 3) ** 2) & (Z > 11) & (Z < 22)
    m.put(fl, lambda x, y, z: np.array([255, 220, 130])[None] * (1 - np.clip((z - 12) / 10, 0, 1))[:, None]
          + np.array([196, 76, 24])[None] * np.clip((z - 12) / 10, 0, 1)[:, None], n=0.06, emit=True)
    m.stain(RU, 0.9, 0.3, 0.5, 0.7)
    m.stain((30, 26, 24), 0.7, 0.4, 0.55, 0.75, seed=5)


@prop("body_bag", foot=(1, 2), h=8)
def body_bag(m, r):
    c = (40, 44, 40)
    m.put(B(m, 1, 3, 0, 15, 29, 0.9) & (fbm3(m.X, m.Y, m.Z, 0.3, 2, 13) > 0.5), (84, 22, 18), n=0.12)
    m.ell(8, 16, 2.2, 5.6, 14, 2.4, c, n=0.06)
    m.ell(8, 27, 3.2, 3.8, 3.6, 2.6, c, n=0.06)
    m.put(B(m, 7.6, 3, 0, 8.4, 30, 6) & (m.m > 0), (120, 120, 116), n=0, paint=True)    # zipper
    m.stain((70, 20, 16), 0.6, 0.35, 0.58, 0.72, zmax=2)


@prop("hesco", foot=(2, 1), h=28)
def hesco(m, r):
    for x0 in (0, 16):
        m.box(x0 + 0.5, 1, 0, x0 + 15.5, 15, 22, (166, 148, 106), n=0.08)               # filled bag
        mesh = B(m, x0 + 0.3, 0.8, 0, x0 + 15.7, 15.2, 22.2) & (m.m > 0) & ((np.floor(m.X) % 4 == 0) | (np.floor(m.Z) % 4 == 0))
        m.put(mesh, (120, 122, 116), n=0.03, paint=True)
        m.put(B(m, x0 + 0.5, 1, 21, x0 + 15.5, 15, 22.2) & (m.m > 0), (130, 112, 80), n=0.08, paint=True)
    m.stain((100, 92, 70), 0.5, 0.3, 0.6, 0.78, zmax=8)
    wear(m, 0.2, 10)
