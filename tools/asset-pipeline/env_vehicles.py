"""Vehicle voxel models (asset contract section 2.5).

Models are built with the front along world +x and the vehicle centre at the
world origin, then resampled to HEADINGS headings (k * 360 / HEADINGS deg;
32 since v0.5.2, so a turning car changes picture every 11.25 deg). The sprite anchor
is the projected centre at ground level.
"""
import numpy as np

from env_kit import Model, ihash, render, rotate_any, smooth, trim, fbm3

TYRE, RIM = (34, 34, 34), (122, 124, 124)
GLASS = (40, 52, 58)
HEAD, TAIL = (226, 220, 184), (156, 34, 26)
HEADINGS = 32


def _glass(x, y, z):
    t = np.clip((z - 14) / 8, 0, 1)
    c = np.array(GLASS) * (1 - t[:, None]) + np.array([96, 112, 116]) * t[:, None] * 0.9
    streak = ((x * 0.8 + z * 1.6 + np.abs(y) * 0.2) % 13) < 1.6
    c[streak] = (128, 146, 146)
    return c


def wheels(m, xs, half_w, r, tyre=TYRE, rim=RIM, flat=False):
    for wx in xs:
        for s in (-1, 1):
            y0, y1 = (half_w - 3.5, half_w) if s > 0 else (-half_w, -half_w + 3.5)
            zc = r if not flat else r - 1.2
            m.cyly(wx, zc, r, y0, y1, tyre, n=0.04, mat=4)
            ry = (half_w - 1, half_w) if s > 0 else (-half_w, -half_w + 1)
            m.cyly(wx, zc, r * 0.52, ry[0], ry[1], rim, n=0.05, mat=4)
            m.cyly(wx, zc, r * 0.18, ry[0], ry[1], (70, 70, 70), n=0, mat=4)


def car_body(m, L, W, z0, ztop, cab, paint, hood_drop=1.0):
    """Lower body + greenhouse. cab = (rear_x, front_x, roof_z, f_slope, r_slope)."""
    X, Y, Z = m.X, m.Y, m.Z
    hl, hw = L / 2, W / 2
    ax, ay = np.abs(X), np.abs(Y)
    corner = (ax > hl - 4.5) & (ay > hw - 4.5) & ((ax - (hl - 4.5)) ** 2 + (ay - (hw - 4.5)) ** 2 > 4.5 ** 2)
    top = ztop - np.clip((X - cab[1]) * 0.06 * hood_drop, 0, 2)
    lower = (ax < hl) & (ay < hw) & (Z > z0) & (Z < top) & ~corner
    lower &= ~((ax > hl - 1.5) & (Z > top - 1.5))                 # rounded nose/tail top edge
    lower &= ~((ay > hw - 1) & (Z > top - 1))
    m.put(lower, paint, n=0.03, mat=1)
    rear, front, roof, fs, rs = cab
    side = hw - 2.5 - (Z - ztop) * 0.18
    gh = (Z >= ztop - 0.5) & (Z < roof) & (X < front - (Z - ztop) * fs) & (X > rear + (Z - ztop) * rs) & (ay < side)
    m.put(gh, paint, n=0.03, mat=1)
    return gh


def paint_glass(m, gh, ztop, roof, pillars):
    X, Y, Z = m.X, m.Y, m.Z
    g = gh & (Z > ztop + 0.6) & (Z < roof - 1.2)
    for p0, p1 in pillars:
        g &= ~((X > p0) & (X < p1))
    m.put(g, _glass, n=0.02, mat=3, paint=True)


def lights(m, hl, hw, zl, front=True, rear=True, tail=TAIL):
    X, Y, Z = m.X, m.Y, m.Z
    if front:
        hm = (X > hl - 1.5) & (np.abs(Y) > hw - 4.5) & (np.abs(Y) < hw - 1) & (Z > zl) & (Z < zl + 2)
        m.put(hm, HEAD, n=0.02, emit=True, paint=True)
        gr = (X > hl - 1.5) & (np.abs(Y) < hw - 5.5) & (Z > zl - 1) & (Z < zl + 2)
        m.put(gr, (34, 36, 38), n=0.05, paint=True)
        m.put(gr & (np.floor(Z) % 2 == 0), (90, 92, 92), n=0.03, paint=True)
    if rear:
        tm = (X < -hl + 1.5) & (np.abs(Y) > hw - 4.5) & (np.abs(Y) < hw - 1) & (Z > zl + 0.5) & (Z < zl + 2.5)
        m.put(tm, tail, n=0.03, emit=True, paint=True)


def bumpers(m, hl, hw, z0, col=(58, 60, 62)):
    X, Y, Z = m.X, m.Y, m.Z
    for s in (-1, 1):
        b = (s * X > hl - 1) & (s * X < hl + 1) & (np.abs(Y) < hw - 1.5) & (Z > z0) & (Z < z0 + 3)
        m.put(b, col, n=0.04)
        p = (s * X > hl) & (s * X < hl + 1) & (np.abs(Y) < 3) & (Z > z0 + 0.5) & (Z < z0 + 2.5)
        m.put(p, (168, 164, 150), n=0.03, paint=True)


def side_details(m, hw, seams, handles, z0, z1, mirror_x):
    X, Y, Z = m.X, m.Y, m.Z
    for sx in seams:
        s = (np.abs(X - sx) < 0.5) & (np.abs(Y) > hw - 1.5) & (Z > z0) & (Z < z1)
        m.c[s & (m.m > 0)] *= 0.55
    for hx in handles:
        h = (np.abs(X - hx) < 1) & (np.abs(Y) > hw - 1) & (Z > z1 - 2) & (Z < z1 - 1)
        m.put(h, (150, 152, 150), n=0, paint=True)
    for s in (-1, 1):
        mm = (X > mirror_x) & (X < mirror_x + 2) & (s * Y > hw - 0.5) & (s * Y < hw + 1.5) & (Z > z1 + 1) & (Z < z1 + 3)
        m.put(mm, (40, 40, 42), n=0.03)


def weather_car(m, seed, rust=0.5, dust=0.35):
    occ = m.m > 0
    X, Y, Z = m.X[occ], m.Y[occ], m.Z[occ]
    c = m.c[occ]
    low = np.clip(1 - (Z - 2) / 9, 0, 1)
    n = fbm3(X, Y, Z, 0.2, 3, seed)
    c = c * (1 - 0.3 * low * (0.5 + n))[:, None]
    body = m.m[occ] == 1
    rs = body & (smooth(fbm3(X, Y, Z, 0.25, 3, seed + 1), 0.62, 0.78) * (0.4 + low) > 0.35 / max(rust, 0.01))
    rc = np.array([112, 62, 36]) * (0.8 + 0.3 * ihash(X.astype(int), Z.astype(int), seed=seed))[:, None]
    c[rs] = rc[rs]
    topf = (Z > np.percentile(Z, 70)) & body
    du = smooth(fbm3(X, Y, Z, 0.3, 2, seed + 2), 0.45, 0.75) * dust
    c[topf] = c[topf] * (1 - du[topf, None]) + np.array([150, 140, 118]) * du[topf, None]
    m.c[occ] = c


def sedan(paint, seed, police=False):
    m = Model(-36, -16, 0, 36, 16, 26, seed)
    L, W, hl, hw = 69, 29, 34.5, 14.5
    gh = car_body(m, L, W, 3.5, 13, (-21, 15, 22.5, 1.0, 0.9), paint)
    arches = np.zeros(m.shape, bool)
    for wx in (-21.5, 21.5):
        arches |= ((m.X - wx) ** 2 + (m.Z - 5) ** 2 < 6.2 ** 2) & (np.abs(m.Y) > hw - 4.2) & (m.m == 1)
    m.cut(arches)
    wheels(m, (-21.5, 21.5), hw - 0.5, 5)
    if police:
        doors = (m.m == 1) & (m.X > -14) & (m.X < 14) & (m.Z < 13) & (np.abs(m.Y) > hw - 2)
        m.put(doors, (176, 174, 166), n=0.03, paint=True)
        roofm = (m.m == 1) & (m.Z > 21)
        m.put(roofm, (176, 174, 166), n=0.03, paint=True)
        bar = (np.abs(m.X + 2) < 2.5) & (np.abs(m.Y) < 9) & (m.Z > 22.5) & (m.Z < 24.5)
        m.put(bar & (m.Y < 0), (206, 52, 36), n=0.03, emit=True)
        m.put(bar & (m.Y >= 0), (60, 90, 190), n=0.03, emit=True)
        m.put(bar & (np.abs(m.Y) < 1.5), (60, 62, 64), n=0, paint=True)
        badge = (np.abs(m.X - 4) < 1.5) & (np.abs(m.Y) > hw - 1) & (m.Z > 8) & (m.Z < 11)
        m.put(badge, (160, 136, 70), n=0, paint=True)
        pb = (m.X > hl) & (m.X < hl + 2) & (np.abs(m.Y) < 9) & (m.Z > 4) & (m.Z < 11)
        m.put(pb & ((np.abs(m.Y) > 7) | (np.floor(m.Z) % 3 == 0)), (40, 40, 40), n=0)
    paint_glass(m, gh, 13, 22.5, [(-3, -1)])
    lights(m, hl, hw, 9.5)
    bumpers(m, hl, hw, 4)
    side_details(m, hw, (-2, 13.5, -19), (10, -5), 4.5, 13, 12)
    weather_car(m, seed, 0.4 if not police else 0.25)
    return m, 4.3, 1.8


def pickup(paint, seed):
    m = Model(-43, -17, 0, 43, 17, 30, seed)
    L, W, hl, hw = 83, 31, 41.5, 15.5
    X, Y, Z = m.X, m.Y, m.Z
    gh = car_body(m, L, W, 4.5, 15, (-6, 16, 26, 0.9, 0.2), paint, hood_drop=0.6)
    bed = (X > -hl + 1) & (X < -7) & (np.abs(Y) < hw - 1) & (Z > 12.5)
    m.cut(bed)
    m.box(-41, -14, 12, -7, 14, 13, (52, 50, 48), n=0.08)          # bed floor
    for k in range(-40, -8, 4):
        m.box(k, -14, 12.5, k + 1, 14, 13, (70, 68, 64), n=0, paint=True)
    m.box(-38, -12, 13, -30, -2, 17, (104, 84, 60), n=0.08)          # junk in the bed
    m.box(-26, 4, 13, -18, 12, 15, (60, 70, 60), n=0.1)
    arches = np.zeros(m.shape, bool)
    for wx in (-26, 26):
        arches |= ((X - wx) ** 2 + (Z - 5.5) ** 2 < 7 ** 2) & (np.abs(Y) > hw - 4.5) & (m.m == 1)
    m.cut(arches)
    wheels(m, (-26, 26), hw - 0.5, 5.6)
    paint_glass(m, gh, 15, 26, [(4, 6)])
    lights(m, hl, hw, 11)
    bumpers(m, hl, hw, 5, (120, 122, 122))
    side_details(m, hw, (-6.5, 15), (12,), 5.5, 15, 13)
    weather_car(m, seed, 0.6, 0.45)
    return m, 5.2, 1.9


def van(paint, seed):
    m = Model(-40, -17, 0, 40, 17, 36, seed)
    L, W, hl, hw = 78, 31, 39, 15.5
    X, Y, Z = m.X, m.Y, m.Z
    ax, ay = np.abs(X), np.abs(Y)
    corner = (ax > hl - 4) & (ay > hw - 4) & ((ax - (hl - 4)) ** 2 + (ay - (hw - 4)) ** 2 > 16)
    body = (ax < hl) & (ay < hw) & (Z > 3.5) & (Z < 33) & ~corner
    nose = (X > 27) & (Z > 15 + (X - 27) * 0.5)
    wind = (X > 21) & (X <= 27) & (Z > 33 - (X - 21) * 3)
    body &= ~nose & ~wind
    body &= ~((ay > hw - 1) & (Z > 32)) & ~((X < -hl + 1) & (Z > 32))
    m.put(body, paint, n=0.03, mat=1)
    arches = ((X - 25) ** 2 + (Z - 5.5) ** 2 < 7 ** 2) | ((X + 24) ** 2 + (Z - 5.5) ** 2 < 7 ** 2)
    m.cut(arches & (ay > hw - 4.5))
    wheels(m, (-24, 25), hw - 0.5, 5.6)
    # windscreen + cab side windows + rear door windows
    ws = (m.m == 1) & (X > 18) & (Z > 17) & (Z < 31) & ((X > 21 + (33 - Z) / 3 - 1.6) | (ay > hw - 1.5)) & (X < 27.5)
    ws &= ~((X > 18) & (X < 20) & (ay > hw - 1.5))
    m.put(ws, _glass, n=0.02, mat=3, paint=True)
    rw = (m.m == 1) & (X < -hl + 1.5) & (Z > 19) & (Z < 29) & (ay < hw - 2) & (ay > 1)
    m.put(rw, _glass, n=0.02, mat=3, paint=True)
    lights(m, hl, hw, 11)
    bumpers(m, hl, hw, 4)
    side_details(m, hw, (17.5, -4, -18), (14, -15), 4.5, 28, 26)
    stripe = (m.m == 1) & (Z > 15) & (Z < 16.5) & (ay > hw - 1)
    m.put(stripe, (98, 70, 56), n=0.03, paint=True)
    weather_car(m, seed, 0.55, 0.4)
    return m, 4.9, 1.95


def wreck(seed):
    m, L, W = sedan((40, 36, 34), seed)
    X, Y, Z = m.X, m.Y, m.Z
    glass = m.m == 3
    m.cut(glass)
    # hollow the cabin so the burnt interior shows through the empty frames
    m.cut((np.abs(Y) < 11) & (Z > 13.5) & (Z < 21.5) & (X > -18) & (X < 11))
    for sx in (-9, 3):
        m.box(sx, -11, 9, sx + 5, -1, 11, (50, 44, 40), n=0.1)
        m.box(sx, 1, 9, sx + 5, 11, 11, (50, 44, 40), n=0.1)
        m.box(sx - 1, -11, 11, sx, 11, 18, (60, 50, 44), n=0.1)
    m.box(7, -6, 13, 9, -3, 16, (40, 40, 40), n=0)                    # steering column
    occ = m.m > 0
    n = fbm3(X[occ], Y[occ], Z[occ], 0.16, 4, seed + 5)
    fine = ihash(X[occ].astype(int), Y[occ].astype(int), Z[occ].astype(int), seed=seed)
    c = np.array([40, 37, 35]) * (0.75 + 0.4 * n + 0.15 * fine)[:, None]
    rust = (n + 0.15 * fine) > 0.68
    c[rust] = np.array([80, 52, 38]) * (0.8 + 0.3 * fine[rust])[:, None]
    ash = (n - 0.1 * fine) < 0.3
    c[ash] = np.array([84, 80, 76]) * (0.8 + 0.3 * fine[ash])[:, None]
    m.c[occ] = c
    m.e[:] = False
    # tyres burnt away: lower the rims and drop the body slightly
    tyres = (np.abs(np.abs(X) - 21.5) < 5.5) & (np.abs(Y) > 10) & (Z < 10.5) & (m.c[..., 0] < 60)
    m.cut(tyres & ((((X - 21.5) ** 2 + (Z - 5) ** 2) > 3.2 ** 2) & (((X + 21.5) ** 2 + (Z - 5) ** 2) > 3.2 ** 2)))
    return m, L, W


MODELS = {
    "sedan_red": lambda: sedan((116, 44, 38), 11),
    "sedan_blue": lambda: sedan((54, 70, 96), 12),
    "sedan_white": lambda: sedan((176, 174, 164), 13),
    "sedan_black": lambda: sedan((40, 40, 42), 14),
    "pickup_green": lambda: pickup((64, 82, 58), 15),
    "pickup_gray": lambda: pickup((108, 110, 108), 16),
    "van_white": lambda: van((170, 168, 158), 17),
    "police": lambda: sedan((36, 36, 40), 18, police=True),
    "wreck_burnt": lambda: wreck(19),
    # v0.3 military bases and safe zones
    "army_jeep": lambda: pickup((76, 82, 56), 20),
    "army_truck": lambda: van((70, 76, 54), 21),
}


def build_vehicles():
    items, meta = [], {}
    for name, fn in MODELS.items():
        m, L, W = fn()
        frames = []
        for k in range(HEADINGS):
            mm = rotate_any(m, np.radians(k * 360.0 / HEADINGS))
            spr = trim(render(mm, outline="full", sky_t=12, smooth_n=2))
            items.append(((name, k), spr.rgba))
            frames.append((spr.anchor, spr.rgba.shape))
        meta[name] = {"length": L, "width": W, "frames": frames}
    return items, meta
