"""Brazilian vehicles (v0.9): populares, peruas, motos and the trio eletrico.

Built like env_vehicles (front along world +x, centre at the origin, 1 voxel =
1/16 m) after the user's reference sheets: A_cars / B_cars_motos (populares,
peruas), A_motos / B_cars_motos (motos, the delivery bike) and A_trio /
B_confetti_trio (the sound truck). No real brands: the hatch has a plain
round badge in its grille, the perua a plain ring on its nose.

Importing this module registers the models in env_vehicles.MODELS after the
originals and lists them in GROUP, so gen_env packs them into their own atlas
pages (vehicles_br*.png) and the original pages stay exactly as they were.

The trio is 12 m long: rendered whole at a diagonal heading its dense voxel
grid would need ~3.4 GB, so render_model() renders it in overlapping slices
along its length and composites them by depth (same pixels as one render).
"""
import numpy as np

import env_vehicles as ev
from env_kit import Model, ihash, fbm3, smooth, transformed, rotate_any, render, trim, Sprite, HD, R

BLACK = (38, 38, 40)
CHROME = (184, 186, 184)
AMBER = (232, 142, 36)
GROUP = {}


# --------------------------------------------------------------------------
# shared helpers
# --------------------------------------------------------------------------
def plan_box(X, Y, hl, hw, r):
    """Inside of a rounded rectangle (plan view), half sizes hl x hw, corner radius r."""
    ax, ay = np.abs(X), np.abs(Y)
    inside = (ax < hl) & (ay < hw)
    cx, cy = ax - (hl - r), ay - (hw - r)
    return inside & ~((cx > 0) & (cy > 0) & (cx * cx + cy * cy > r * r))


def steel_wheels(m, xs, half_w, r, tyre_w=3.4, disc=(150, 152, 150), cap=None, zc=None):
    """Tyres with plain steel discs (small hub, ring of holes), or a chrome
    hub cap when `cap` is given."""
    X, Y, Z = m.X, m.Y, m.Z
    zc = r if zc is None else zc
    for wx in xs:
        rr = np.sqrt((X - wx) ** 2 + (Z - zc) ** 2)
        for s in (-1, 1):
            sy = s * Y
            tyre = (rr < r) & (sy > half_w - tyre_w) & (sy < half_w)
            # rounded shoulders of the tyre
            tyre &= ~((rr > r - 0.9) & ((sy > half_w - 0.5) | (sy < half_w - tyre_w + 0.5)))
            m.put(tyre, ev.TYRE, n=0.05, mat=4)
            face = (sy > half_w - 0.9) & (sy < half_w + 0.15)
            m.put(face & (rr < r * 0.66), disc, n=0.04, mat=4)
            m.put(face & (rr < r * 0.66) & (rr > r * 0.56), tuple(int(c * 0.7) for c in disc), n=0.03, mat=4)
            ang = np.arctan2(Z - zc, X - wx)
            holes = face & (rr > r * 0.3) & (rr < r * 0.46) & (np.cos(ang * 5) > 0.55)
            m.put(holes, (54, 54, 54), n=0, mat=4)
            if cap is not None:
                m.put((sy > half_w - 0.6) & (sy < half_w + 0.45) & (rr < r * 0.5), cap, n=0.03, mat=4)
            m.put(face & (rr < r * 0.17), (92, 92, 90), n=0, mat=4)


def rust_dots(m, seed, density=0.02, streak=3.0, col=(132, 70, 36), mats=(1,), zsplit=None, upper=0.25):
    """Small rust spots with runs below them, like the drawings' weathered
    paint (dots of 1 voxel, streaks `streak` voxels long). Above `zsplit`
    the density drops to `upper` of it (clean roofs, rusty sills)."""
    occ = np.isin(m.m, mats)
    idx = np.nonzero(occ)
    X, Y, Z = m.X[idx], m.Y[idx], m.Z[idx]
    vx, vy, vz = np.floor(X), np.floor(Y), np.floor(Z)
    dens = np.full(len(X), density) if zsplit is None else np.where(Z < zsplit, density, density * upper)
    spot = ihash(vx, vy, vz, seed=seed) < dens
    run = np.zeros(len(X), bool)
    for k in range(1, int(streak) + 1):
        run |= ihash(vx, vy, vz + k, seed=seed) < dens * 0.6
    c = m.c[idx]
    var = 0.75 + 0.45 * ihash(vx, vz, seed=seed + 1)
    c[run] = c[run] * 0.55 + np.array(col) * 0.45 * var[run, None]
    c[spot] = np.array(col) * var[spot, None]
    m.c[idx] = c


def grime_low(m, seed, amount=0.35, height=9.0, col=(96, 80, 60)):
    """Road dirt splashed on the lower body."""
    occ = m.m > 0
    X, Y, Z = m.X[occ], m.Y[occ], m.Z[occ]
    low = np.clip(1.0 - (Z - 3.0) / height, 0, 1) ** 1.4
    n = fbm3(X, Y, Z, 0.3, 3, seed + 7)
    w = amount * low * (0.5 + 0.8 * n)
    m.c[occ] = m.c[occ] * (1 - w[:, None]) + np.array(col) * w[:, None]


def mirror(m, x, hw, z0, s, reach=1.8, rise=2.6, col=BLACK):
    """Door mirror on side s (+1 / -1): a short arm out of the door top and a
    black head."""
    m.seg((x, s * (hw - 0.6), z0), (x - 0.3, s * (hw + reach - 0.6), z0 + rise * 0.6), 0.35, col, n=0.03)
    m.ell(x - 0.4, s * (hw + reach), z0 + rise, 1.1, 0.9, 1.4, col, n=0.04)


def plate(m, x0, x1, ay, z0, z1, col=(206, 204, 192)):
    """Number plate with dark marks (no readable text)."""
    X, Y, Z = m.X, m.Y, m.Z
    p = (X > x0) & (X < x1) & (np.abs(Y) < ay) & (Z > z0) & (Z < z1)
    m.put(p, col, n=0.02)
    zm = (z0 + z1) * 0.5
    marks = p & (np.abs(Z - zm) < (z1 - z0) * 0.22) & (np.abs(Y) < ay - 0.6) & (np.floor((Y + ay) * 1.4) % 3 != 0)
    m.put(marks, (46, 46, 50), n=0, paint=True)


# --------------------------------------------------------------------------
# popular: small boxy 4-door hatchback (A_cars, B_cars_motos)
# --------------------------------------------------------------------------
def popular(paint, seed, rust=0.007):
    m = Model(-32, -16, 0, 32, 16, 27, seed)
    X, Y, Z = m.X, m.Y, m.Z
    hl, hw = 29.5, 12.8
    ax, ay = np.abs(X), np.abs(Y)
    belt, roof = 13.6, 25.0
    wx2, wr = 18.2, 5.1
    # lower body: short bonnet falling ~1.6 voxels to the nose, upright tail
    top = belt - np.clip((X - 12.5) * 0.09, 0, 1.7)
    lower = plan_box(X, Y, hl, hw, 3.0) & (Z > 3.6) & (Z < top)
    lower &= ~((X > hl - 1.2) & (Z > top - 1.0))
    lower &= ~((ay > hw - 0.8) & (Z > top - 0.8))
    lower &= ~((X < -hl + 1.0) & (Z > top - 0.8))
    lower &= ~((ax > hl - 0.8) & (Z < 4.6))
    m.put(lower, paint, n=0.025, mat=1)
    # greenhouse: raked windscreen, flat roof, near-vertical tailgate
    zr = np.maximum(Z - belt, 0)
    side = hw - 1.0 - zr * 0.10
    front = 12.5 - zr * 0.95
    rear = -29.0 + zr * 0.2
    gh = (Z >= belt - 0.5) & (Z < roof) & (X < front) & (X > rear) & (ay < side)
    gh &= ~((Z > roof - 1.1) & ((ay > side - 1.1) | (X > front - 1.1) | (X < rear + 1.1)))
    m.put(gh, paint, n=0.025, mat=1)
    # glass: windscreen, three side windows a side, tailgate window
    zg0, zg1 = belt + 0.8, roof - 1.5
    sidew = gh & (ay > side - 1.6) & (Z > zg0) & (Z < zg1)
    sidew &= ((X > -3.4) & (X < front - 1.5)) | ((X > -17.2) & (X < -5.0)) | ((X > -25.2) & (X < -18.8))
    ws = gh & (X > front - 1.7) & (ay < side - 1.1) & (Z > zg0) & (Z < roof - 1.2)
    rw = gh & (X < rear + 1.6) & (ay < side - 1.7) & (Z > belt + 2.4) & (Z < zg1)
    m.put(sidew | ws | rw, ev._glass, n=0.02, mat=3, paint=True)
    # wheel arches and steel wheels
    arch = np.zeros(m.shape, bool)
    for wx in (-wx2, wx2):
        arch |= ((X - wx) ** 2 + (Z - wr) ** 2 < (wr + 1.3) ** 2) & (ay > hw - 4.2)
    m.cut(arch & (m.m == 1))
    steel_wheels(m, (-wx2, wx2), hw - 0.5, wr, tyre_w=3.3)
    # front: square headlamps, amber corner lights, black grille, plain badge
    head = (X > hl - 1.6) & (ay > hw - 5.4) & (ay < hw - 1.7) & (Z > 8.8) & (Z < 12.0)
    m.put(head, ev.HEAD, n=0.02, emit=True, paint=True)
    ind = (((X > hl - 1.6) & (ay >= hw - 1.7)) | ((ay > hw - 1.2) & (X > hl - 3.0))) & (Z > 8.8) & (Z < 12.0)
    m.put(ind, AMBER, n=0.03, emit=True, paint=True)
    grille = (X > hl - 1.6) & (ay < hw - 5.7) & (Z > 8.4) & (Z < 12.1)
    m.put(grille, (30, 30, 32), n=0.04, paint=True)
    m.put(grille & (np.floor(Z * 2.0) % 2 == 0) & (Z > 8.9) & (Z < 11.7) & (ay < hw - 6.3), (70, 72, 72), n=0.03, paint=True)
    m.put((X > hl - 0.4) & (X < hl + 0.7) & ((Y + 1.5) ** 2 + (Z - 10.3) ** 2 < 1.15 ** 2), (196, 196, 188), n=0.02)
    # thick black bumpers wrapping round the corners, side rubbing strips
    for s in (-1, 1):
        b = plan_box(X, Y, hl + 1.0, hw + 0.4, 3.6) & ~plan_box(X, Y, hl - 1.6, hw - 0.6, 3.0)
        b &= (s * X > hl - 7.5) & (Z > 3.8) & (Z < 8.4)
        m.put(b, BLACK, n=0.05)
        plate(m, *((hl + 0.5, hl + 1.5) if s > 0 else (-hl - 1.5, -hl - 0.5)), 3.4, 4.8, 7.4)
    strip = (ay > hw - 0.7) & (ay < hw + 0.35) & (Z > 8.4) & (Z < 9.5) & (ax < hl - 6.0)
    for wx in (-wx2, wx2):
        strip &= (X - wx) ** 2 + (Z - wr) ** 2 > (wr + 1.6) ** 2
    m.put(strip, BLACK, n=0.04)
    # rear lights: tall red lamps on the corners
    m.put((X < -hl + 1.4) & (ay > hw - 3.6) & (ay < hw - 0.6) & (Z > 8.6) & (Z < 13.2), ev.TAIL, n=0.03, emit=True, paint=True)
    # doors: seams, handles; black mirrors on the front doors
    ev.side_details(m, hw, (12.2, -4.2, -18.0), (-1.6, -15.4), 3.6, belt, 99)
    for s in (-1, 1):
        mirror(m, 10.8, hw, belt - 0.2, s, reach=1.6, rise=2.4)
    # bonnet creases
    m.c[(m.m == 1) & (X > 13.0) & (Z > top - 0.6) & (np.abs(ay - 7.4) < 0.35)] *= 0.84
    ev.weather_car(m, seed, 0.25, 0.12)
    rust_dots(m, seed + 3, rust, streak=3)
    grime_low(m, seed)
    return m, 3.69, 1.6


# --------------------------------------------------------------------------
# perua: split-windscreen van, two-tone (A_cars, B_cars_motos)
# --------------------------------------------------------------------------
def perua(lower, upper, seed, v_front=True, rust=0.02):
    m = Model(-37, -17, 0, 37, 17, 35, seed)
    X, Y, Z = m.X, m.Y, m.Z
    hl, hw = 34.5, 14.0
    ax, ay = np.abs(X), np.abs(Y)
    top, belt = 33.0, 18.6
    up = np.clip(Z - belt, 0, None)
    dn = np.clip(belt - Z, 0, None)
    fx = hl - up * 0.26 - dn * 0.05          # windscreen leans back, nose bulges a little
    rx = -hl + up * 0.06
    side = hw - up * 0.06
    rc = np.where(X > 0, 6.0, 5.0)
    cx = np.maximum(X - (fx - rc), 0) + np.maximum((rx + rc) - X, 0)
    cy = ay - (side - rc)
    body = (X < fx) & (X > rx) & (ay < side) & (Z > 4.8) & (Z < top)
    body &= ~((cx > 0) & (cy > 0) & (cx * cx + cy * cy > rc * rc))
    # loaf roof: big radius along the sides and over both ends
    zt = Z - (top - 6.0)
    for d, rr in ((ay - (side - 6.0), 6.0), (X - (fx - 5.0), 5.0), ((rx + 5.0) - X, 5.0)):
        zz = Z - (top - rr)
        body &= ~((zz > 0) & (d > 0) & (zz * zz + d * d > rr * rr))
    body &= ~((ax > hl - 2.0) & (Z < 6.0))
    m.put(body, upper, n=0.025, mat=1)
    # two-tone: coloured below the belt; the white V comes down the nose
    paint_low = (m.m == 1) & (Z < belt)
    vee = 9.4 + ay * 0.97
    if v_front:
        paint_low &= ~((X > hl - 7.0) & (Z > vee) & (ay < 10.5))
    m.put(paint_low, lower, n=0.025, mat=1, paint=True)
    nose = (m.m == 1) & (X > hl - 2.2) & (Z < belt)
    m.c[nose & (np.abs(Z - vee) < 0.5) & (ay < 10.0)] *= 0.62     # the V's edge / pressed line
    # wheels under the cab and behind the sliding door
    wf, wb, wr = 21.0, -15.5, 5.4
    arch = np.zeros(m.shape, bool)
    for wx in (wb, wf):
        arch |= ((X - wx) ** 2 + (Z - wr) ** 2 < (wr + 1.4) ** 2) & (ay > hw - 4.6)
    m.cut(arch & (m.m == 1))
    steel_wheels(m, (wb, wf), hw - 0.4, wr, tyre_w=3.5, disc=(168, 168, 162), cap=(204, 204, 198))
    # split windscreen, cab windows with vent wings, four windows each side, rear window
    ws = (m.m == 1) & (X > fx - 1.8) & (Z > belt + 0.9) & (Z < top - 4.2) & (ay < side - 2.4) & (ay > 0.6)
    zs0, zs1 = belt + 1.0, top - 4.6
    sw = (m.m == 1) & (ay > side - 1.6) & (Z > zs0) & (Z < zs1)
    wins = [(19.6, 25.8), (26.4, 28.3), (6.2, 17.4), (-6.0, 4.6), (-18.2, -7.6), (-28.6, -19.8)]
    sel = np.zeros(m.shape, bool)
    for a, b in wins:
        cxw = np.maximum(np.maximum(a + 1.2 - X, X - (b - 1.2)), 0)
        czw = np.maximum(np.maximum(zs0 + 1.2 - Z, Z - (zs1 - 1.2)), 0)
        sel |= (X > a) & (X < b) & (cxw * cxw + czw * czw < 1.44)
    rw = (m.m == 1) & (X < rx + 1.7) & (Z > belt + 1.6) & (Z < top - 4.8) & (ay < side - 4.0)
    m.put(ws | (sw & sel) | rw, ev._glass, n=0.02, mat=3, paint=True)
    # nose: round lamps in chrome rings, amber indicators, plain ring badge, air vents
    for s in (-1, 1):
        yc, zc = s * 9.0, 12.4
        d2 = (Y - yc) ** 2 + (Z - zc) ** 2
        m.put((d2 < 2.5 ** 2) & (X > hl - 1.4) & (X < hl + 0.6), CHROME, n=0.03)
        m.put((d2 < 1.9 ** 2) & (X > hl - 1.2) & (X < hl + 0.9), ev.HEAD, n=0.02, emit=True)
        m.put(((Y - s * 9.4) ** 2 + (Z - 16.4) ** 2 < 0.9 ** 2) & (X > hl - 1.6) & (X < hl + 0.4), AMBER, n=0.03, emit=True)
        vent = (m.m == 1) & (X > fx - 1.0) & (s * Y > 3.6) & (s * Y < 8.0) & (Z > 16.0) & (Z < 17.9)
        m.put(vent, (44, 44, 46), n=0.03, paint=True)
        m.put(vent & (np.floor(Z * 2) % 2 == 0), (112, 112, 108), n=0.02, paint=True)
    ring = (X > hl - 1.2) & (X < hl + 0.5) & (np.abs(np.sqrt(Y ** 2 + (Z - 13.4) ** 2) - 2.3) < 0.55)
    m.put(ring, CHROME, n=0.02)
    # blade bumpers in the upper colour, wrapping the corners
    for s in (-1, 1):
        b = plan_box(X, Y, hl + 1.8, hw + 0.6, 7.5) & ~plan_box(X, Y, hl - 0.8, hw - 0.6, 6.0)
        b &= (s * X > hl - 9.0) & (Z > 5.4) & (Z < 9.2)
        b &= ~((Z > 8.4) & ~plan_box(X, Y, hl + 1.0, hw, 7.0))     # rounded top edge
        m.put(b, upper, n=0.035)
        if s < 0:
            plate(m, -hl - 1.6, -hl - 0.4, 3.4, 9.8, 12.4)
    # doors, handles, louvres, tail lamps, roof ribs and the drip rail
    ev.side_details(m, hw, (28.8, 17.4, 16.6, -5.0, -19.0), (18.0, 14.8), 5.0, belt, 99)
    louv = (m.m == 1) & (ay > side - 1.2) & (X > -28.4) & (X < -22.0) & (Z > 12.0) & (Z < 17.2)
    m.c[louv & (np.floor(Z * 1.25) % 2 == 0)] *= 0.42
    m.put((m.m == 1) & (X < rx + 1.4) & (ay > hw - 4.2) & (ay < hw - 1.4) & (Z > 12.0) & (Z < 15.8),
          ev.TAIL, n=0.03, emit=True, paint=True)
    lid = (m.m == 1) & (X < rx + 1.2) & (ay < 8.0) & (Z > 8.5) & (Z < 16.5)
    m.c[lid & ((np.abs(ay - 7.6) < 0.35) | (np.abs(Z - 16.2) < 0.3) | (np.abs(Z - 8.8) < 0.3))] *= 0.6
    roofc = (m.m == 1) & (Z > top - 1.6)
    for rxb in (-16.0, 0.0, 16.0):
        m.c[roofc & (np.abs(X - rxb) < 0.45)] *= 0.74
    m.c[(m.m == 1) & (ay > side - 1.0) & (np.abs(Z - (top - 4.0)) < 0.3)] *= 0.72
    for s in (-1, 1):
        mirror(m, hl - 5.5, hw, belt + 0.4, s, reach=1.9, rise=2.6)
    ev.weather_car(m, seed, 0.3, 0.1)
    rust_dots(m, seed + 3, rust, streak=4, zsplit=belt, upper=0.2)
    grime_low(m, seed, 0.4)
    return m, 4.31, 1.75


# --------------------------------------------------------------------------
# motos: 150 cc commuter bikes (A_motos, B_cars_motos)
# --------------------------------------------------------------------------
def moto(paint, seed, decal=(226, 222, 210), accent=(40, 70, 150), fender=None, side_col=None,
         bau=None, tank_col=None):
    """150 cc commuter bike, front along +x, 2.0 m long (A_motos / B_cars_motos):
    big round chrome-rimmed headlight, body-colour tank with a plain two-stripe
    decal (no brand), black two-level seat, silver engine with a round chrome
    clutch cover, chrome exhaust on the right, wire-spoked silver rims.
    `bau` = colour of the delivery box (moto_entrega)."""
    m = Model(-19, -7, 0, 18, 7, 24, seed)
    X, Y, Z = m.X, m.Y, m.Z
    ay = np.abs(Y)
    fender = paint if fender is None else fender
    side_col = paint if side_col is None else side_col
    tank_col = paint if tank_col is None else tank_col
    zc, rw = 5.0, 5.0
    wf, wr = 10.6, -10.6
    silver = (168, 168, 164)
    bright = (206, 208, 204)
    # frame (black tubes), swingarm, rear shocks with chrome springs, footrests
    m.seg((6.6, 0, 15.2), (4.2, 0, 7.6), 0.65, BLACK, n=0.03)
    m.seg((6.6, 0, 15.4), (-3.6, 0, 11.6), 0.6, BLACK, n=0.03)
    for s in (-1, 1):
        m.seg((-3.6, s * 1.7, 11.6), (-13.6, s * 1.5, 11.4), 0.42, BLACK, n=0.03)
        m.seg((-3.0, s * 1.9, 6.4), (wr, s * 1.9, zc), 0.62, BLACK, n=0.03)
        m.seg((-10.0, s * 2.4, 5.9), (-8.0, s * 2.3, 12.0), 0.62, (52, 52, 54), n=0.03)
        spring = (np.abs(s * Y - 2.35) < 0.8) & (X > -10.6) & (X < -7.4) & (Z > 7.0) & (Z < 11.4)
        spring &= np.abs((X + 10.0) - (Z - 5.9) * (2.0 / 6.1)) < 0.9
        m.put(spring & (np.floor(Z * 2.0) % 2 == 0), bright, n=0.03)
        m.seg((-1.2, s * 2.0, 6.0), (-1.2, s * 3.7, 5.8), 0.4, BLACK, n=0.02)
    # engine: dark silver crankcase, finned cylinder leaning forward, carb box,
    # round chrome clutch cover on the right, round cover on the left
    m.rbox(-3.2, -2.0, 4.4, 3.6, 2.0, 9.4, (98, 98, 96), r=1.1, n=0.03)
    m.seg((1.4, 0, 8.6), (3.4, 0, 12.0), 1.8, (80, 80, 80), n=0.03)
    fins = (ay < 2.0) & (Z > 8.8) & (Z < 12.3) & (X > -0.6) & (X < 5.6) & (m.m > 0)
    fins &= np.abs((X - 1.4) * 0.86 - (Z - 8.6) * 0.5) < 2.2
    m.c[fins & (np.floor(Z * 1.6) % 2 == 0)] = (146, 146, 142)
    m.box(-3.0, -1.5, 9.0, -0.4, 1.5, 11.4, (50, 50, 52), n=0.03)
    m.cyly(0.4, 6.8, 2.1, -2.55, -1.9, bright, n=0.02)
    m.cyly(0.4, 6.8, 0.9, -2.75, -2.4, silver, n=0.02)
    m.cyly(-1.2, 6.4, 1.5, 1.9, 2.4, silver, n=0.03)
    # chain (left), exhaust (right): header, chrome muffler rising to the axle
    m.seg((-1.6, 2.2, 6.6), (wr, 2.2, 6.0), 0.32, (40, 38, 36), n=0.03)
    m.seg((-1.6, 2.2, 5.6), (wr, 2.2, 4.0), 0.32, (40, 38, 36), n=0.03)
    m.seg((3.8, -0.8, 9.6), (3.0, -2.0, 4.6), 0.55, bright, n=0.03)
    m.seg((3.0, -2.0, 4.6), (-4.4, -2.6, 4.4), 0.55, bright, n=0.03)
    m.seg((-4.4, -2.8, 4.6), (-13.4, -3.1, 7.8), 1.2, CHROME, r1=1.0, n=0.03)
    m.c[(m.m > 0) & (Y < -2.0) & (X > -8.6) & (X < -6.4) & (Z > 4.0) & (Z < 7.4)] = (92, 92, 90)
    m.seg((-13.2, -3.1, 7.7), (-14.0, -3.1, 8.0), 0.7, (60, 60, 60), n=0.02)
    # wheels: black tyre, silver rim, wire spokes, hub; front brake disc
    for wx in (wf, wr):
        rr = np.sqrt((X - wx) ** 2 + (Z - zc) ** 2)
        ang = np.arctan2(Z - zc, X - wx)
        tyre = (rr < rw) & (rr > 3.5) & (ay < 1.1)
        tyre &= ~((rr > rw - 0.7) & (ay > 0.75))
        m.put(tyre, ev.TYRE, n=0.05, mat=4)
        m.put((rr <= 3.5) & (rr > 2.9) & (ay < 0.75), silver, n=0.04, mat=4)
        spokes = (rr <= 2.9) & (rr > 0.9) & (ay < 0.35) & (np.cos(ang * 9) > 0.82)
        m.put(spokes, (150, 150, 146), n=0.03, mat=4)
        m.put((rr <= 1.0) & (ay < 1.25), silver, n=0.03, mat=4)
    rr = np.sqrt((X - wf) ** 2 + (Z - zc) ** 2)
    m.put((rr < 2.6) & (rr > 1.0) & (Y < -1.1) & (Y > -1.5), (176, 176, 172), n=0.03, mat=4)
    # front fork (chrome stanchions into silver lowers), body-colour fender
    for s in (-1, 1):
        m.seg((wf, s * 1.6, zc), (8.9, s * 1.6, 9.8), 0.75, silver, n=0.03)
        m.seg((9.3, s * 1.6, 8.8), (6.9, s * 1.6, 16.0), 0.5, bright, n=0.02)
    ang = np.degrees(np.arctan2(Z - zc, X - wf))
    m.put((rr > 5.4) & (rr < 6.1) & (ang > 20) & (ang < 128) & (ay < 1.35), fender, n=0.03)
    # big round headlight: black shell, chrome rim, cream lens; indicators
    m.ell(8.0, 0, 14.0, 1.5, 2.0, 2.0, BLACK, n=0.03)
    m.cylx(0, 14.0, 2.25, 8.4, 9.6, bright, n=0.02)
    m.cylx(0, 14.0, 1.75, 9.0, 9.9, ev.HEAD, n=0.02, emit=True)
    m.box(6.0, -1.4, 16.4, 7.6, 1.4, 17.6, BLACK, n=0.03)
    m.box(6.6, -0.8, 17.0, 7.7, 0.8, 17.8, (190, 190, 180), n=0.02)
    for s in (-1, 1):
        m.seg((7.8, s * 1.7, 13.2), (8.3, s * 3.0, 13.2), 0.25, BLACK, n=0.02)
        m.ell(8.5, s * 3.3, 13.2, 0.65, 0.55, 0.5, AMBER, n=0.02, emit=True)
        m.seg((-14.0, s * 1.0, 11.2), (-14.4, s * 2.4, 11.2), 0.22, BLACK, n=0.02)
        m.ell(-14.5, s * 2.7, 11.2, 0.55, 0.45, 0.4, AMBER, n=0.02, emit=True)
    # handlebar with risers and grips, round black mirrors on tall stems
    m.seg((5.8, -5.2, 17.2), (5.8, 5.2, 17.2), 0.38, (60, 60, 62), n=0.02)
    for s in (-1, 1):
        m.seg((6.4, s * 1.2, 16.0), (5.8, s * 1.6, 17.2), 0.35, (60, 60, 62), n=0.02)
        m.seg((5.8, s * 4.0, 17.2), (5.8, s * 5.6, 17.2), 0.55, (30, 30, 30), n=0.02)
        m.seg((5.9, s * 3.6, 17.3), (5.2, s * 4.5, 20.4), 0.24, BLACK, n=0.02)
        m.ell(5.2, s * 4.8, 20.9, 0.55, 1.25, 0.85, BLACK, n=0.03)
    # tank: body colour, plain two-stripe decal on each side
    yr = 3.1 * (1.0 - 0.22 * np.clip(-X / 5.0, 0, 1))
    tank = ((X - 1.8) / 5.2) ** 2 + (Y / yr) ** 2 + ((Z - 13.3) / 2.6) ** 2 <= 1.0
    tank &= (Z > 11.6) & ~((X > 5.2) & (Z > 13.8 + (X - 5.2) * 0.5))
    m.put(tank, tank_col, n=0.03)
    band = tank & (ay > 2.0) & (X > -2.2) & (X < 5.0)
    m.put(band & (np.abs((Z - 13.5) - (X - 2.0) * 0.14) < 0.75), decal, n=0.02, paint=True)
    m.put(band & (np.abs((Z - 12.4) - (X - 2.0) * 0.14) < 0.42) & (X > -1.0) & (X < 4.4), accent, n=0.02, paint=True)
    # black two-level seat
    top = np.where(X < -6.6, 14.3, 13.7)
    seat = (X > -12.4) & (X < -2.4) & (ay < 2.4) & (Z > 11.8) & (Z < top)
    seat &= ~((ay > 1.8) & (Z > top - 0.7))
    seat &= ~((X > -3.4) & (Z > 13.7 - (X + 3.4) * 1.2))
    m.put(seat, (34, 34, 36), n=0.05)
    m.put(seat & (np.abs(X + 6.6) < 0.4) & (Z > 13.2), (22, 22, 24), n=0, paint=True)
    # side covers and the tail cowl in body colour, light stripe on the tail
    sc = (X > -8.8) & (X < -2.6) & (ay < 2.3) & (Z > 8.8) & (Z < 11.9)
    sc &= Z > 8.8 + np.clip(-6.2 - X, 0, None) * 0.9
    m.put(sc, side_col, n=0.03)
    tail = (X > -15.0) & (X < -8.6) & (ay < 2.0 - np.clip(-10.0 - X, 0, None) * 0.18)
    tail &= (Z > 10.6 + np.clip(-8.6 - X, 0, None) * 0.18) & (Z < 12.0 + np.clip(-11.0 - X, 0, None) * 0.55)
    tail &= ~seat
    m.put(tail, side_col, n=0.03)
    m.put(tail & (ay > 1.2) & (np.abs((Z - 11.5) - (-8.6 - X) * 0.22) < 0.35), decal, n=0.02, paint=True)
    m.put((X > -15.3) & (X < -14.4) & (ay < 1.1) & (Z > 12.0) & (Z < 13.4), ev.TAIL, n=0.02, emit=True)
    m.seg((-14.0, 0, 10.8), (-15.4, 0, 8.6), 0.5, BLACK, n=0.03)
    m.box(-15.9, -1.5, 7.2, -15.2, 1.5, 9.6, (168, 168, 160), n=0.02)
    rr = np.sqrt((X - wr) ** 2 + (Z - zc) ** 2)
    ang = np.degrees(np.arctan2(Z - zc, X - wr))
    m.put((rr > 5.4) & (rr < 5.9) & (ang > 95) & (ang < 150) & (ay < 1.2), BLACK, n=0.03)
    if bau is not None:
        # delivery rack and the box (bau): dark panel on the face toward the rider
        m.box(-16.0, -2.4, 13.6, -8.8, 2.4, 14.2, (60, 60, 62), n=0.03)
        x0, x1 = -18.2, -10.0
        m.rbox(x0, -3.9, 14.2, x1, 3.9, 21.6, bau, r=0.6, n=0.03)
        face = (X > x1 - 0.9) & (X < x1 + 0.2) & (np.abs(Y) < 3.0) & (Z > 15.0) & (Z < 20.6)
        m.put(face & (m.m > 0), (62, 40, 40), n=0.03, paint=True)
        m.c[(m.m > 0) & (X < x1) & (X > x0) & (np.abs(Z - 20.8) < 0.3)] *= 0.62
    # light weathering: dust low down, a few scuffs on the paint
    grime_low(m, seed, 0.14, height=6.0)
    rust_dots(m, seed + 5, 0.004, streak=1, col=(110, 70, 44), mats=(1,))
    return m, 2.0, 0.75


# --------------------------------------------------------------------------
# trio eletrico (A_trio / B_confetti_trio)
# --------------------------------------------------------------------------
SILVER = (176, 178, 180)
SPK = (30, 30, 34)


def _win(m, x0, x1, y0, y1, z0, z1):
    """Index window of the cells inside a world-voxel box and the cell centre
    coordinates there: masks for small parts of a large model stay cheap."""
    o = m.org

    def rng(a, b, ax):
        i0 = max(0, int(np.floor((a - o[ax]) * R)))
        i1 = min(m.shape[ax], int(np.ceil((b - o[ax]) * R)))
        return slice(i0, max(i0, i1))
    sl = (rng(x0, x1, 0), rng(y0, y1, 1), rng(z0, z1, 2))
    return sl, m.X[sl], m.Y[sl], m.Z[sl]


def _putw(m, sl, mask, col, **kw):
    full = np.zeros(m.shape, bool)
    full[sl] = mask
    m.put(full, col, **kw)


def boxw(m, x0, y0, z0, x1, y1, z1, col, **kw):
    sl, X, Y, Z = _win(m, x0, x1, y0, y1, z0, z1)
    _putw(m, sl, (X > x0) & (X < x1) & (Y > y0) & (Y < y1) & (Z > z0) & (Z < z1), col, **kw)


def ellw(m, cx, cy, cz, rx, ry, rz, col, **kw):
    sl, X, Y, Z = _win(m, cx - rx - 1, cx + rx + 1, cy - ry - 1, cy + ry + 1, cz - rz - 1, cz + rz + 1)
    _putw(m, sl, ((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2 + ((Z - cz) / rz) ** 2 <= 1.0, col, **kw)


def speaker(m, axis, side, face, u, z, r, rim=(84, 84, 88)):
    """Round speaker set into the face of a black cabinet: surround, recessed
    cone, dust cap and a light ring. `axis` 'y' (side faces, u = x) or 'x'
    (front/rear faces, u = y); the face is at side * face."""
    if axis == "y":
        a0, a1 = (face - 2.4, face + 0.6) if side > 0 else (-face - 0.6, -face + 2.4)
        sl, X, Y, Z = _win(m, u - r - 1, u + r + 1, a0, a1, z - r - 1, z + r + 1)
        rr = np.sqrt((X - u) ** 2 + (Z - z) ** 2)
        dep = side * Y
    else:
        a0, a1 = (face - 2.4, face + 0.6) if side > 0 else (-face - 0.6, -face + 2.4)
        sl, X, Y, Z = _win(m, a0, a1, u - r - 1, u + r + 1, z - r - 1, z + r + 1)
        rr = np.sqrt((Y - u) ** 2 + (Z - z) ** 2)
        dep = side * X
    mm, ee = m.m[sl], m.e[sl]
    cut = (rr < r * 0.8) & (dep > face - 1.0)
    mm[cut] = 0
    ee[cut] = False
    surf = (mm > 0) & (dep > face - 2.4)
    _putw(m, sl, surf & (rr >= 0.8 * r) & (rr < r), rim, n=0.03, mat=3)
    _putw(m, sl, surf & (rr < 0.8 * r) & (rr >= 0.34 * r), (54, 54, 58), n=0.05, mat=3)
    _putw(m, sl, surf & (rr < 0.34 * r), (108, 108, 112), n=0.03, mat=3)
    _putw(m, sl, surf & (np.abs(rr - 0.9 * r) < 0.3), (138, 138, 142), n=0.02, mat=3)
    _putw(m, sl, surf & (np.abs(rr - 0.58 * r) < 0.25), (70, 70, 74), n=0.02, mat=3)


def horn(m, side, face, x, z, hx, hz):
    """Square horn cabinet front on a side face: grey surround, recessed
    black throat with a small driver."""
    a0, a1 = (face - 2.4, face + 0.6) if side > 0 else (-face - 0.6, -face + 2.4)
    sl, X, Y, Z = _win(m, x - hx - 1, x + hx + 1, a0, a1, z - hz - 1, z + hz + 1)
    dep = side * Y
    du, dv = np.abs(X - x), np.abs(Z - z)
    mm, ee = m.m[sl], m.e[sl]
    inner = (du < hx - 1.6) & (dv < hz - 1.6)
    cut = inner & (dep > face - 1.0)
    mm[cut] = 0
    ee[cut] = False
    surf = (mm > 0) & (dep > face - 2.4)
    ring = (du < hx) & (dv < hz) & ~inner
    _putw(m, sl, surf & ring, (88, 88, 92), n=0.03, mat=3)
    _putw(m, sl, surf & inner, (26, 26, 28), n=0.04, mat=3)
    _putw(m, sl, surf & inner & ((du / (hx - 1.6)) ** 2 + (dv / (hz - 1.6)) ** 2 < 0.2), (96, 96, 100), n=0.02, mat=3)


def carnival_mask(m, side, face, cx, cz, s=1.0):
    """Gold carnival mask (two eye holes, wings flaring up at the sides) and
    sparkles painted on the purple banner."""
    a0, a1 = (face - 1.2, face + 0.6) if side > 0 else (-face - 0.6, -face + 1.2)
    sl, X, Y, Z = _win(m, cx - 21 * s, cx + 21 * s, a0, a1, cz - 9 * s, cz + 10 * s)
    u, v = np.abs(X - cx) / s, (Z - cz) / s

    def shape(g):
        lobe = ((u - 6.6) / (8.6 - g)) ** 2 + (v / (5.4 - g)) ** 2 <= 1
        wing = ((u - 13.6) / (4.8 - g)) ** 2 + ((v - 3.6 - (u - 13.6) * 0.35) / (3.0 - g)) ** 2 <= 1
        return lobe | wing
    eyes = ((u - 6.0) / 3.3) ** 2 + ((v - 0.7) / 1.8) ** 2 <= 1
    notch = (u < 2.6) & (v < -1.4 - u * 0.5)
    body = shape(0.0) & ~eyes & ~notch
    core = shape(1.0) & ~(((u - 6.0) / 4.3) ** 2 + ((v - 0.7) / 2.8) ** 2 <= 1) & ~((u < 3.6) & (v < -0.4 - u * 0.5))
    surf = (m.m[sl] > 0) & (side * Y > face - 1.2)
    _putw(m, sl, surf & body, (178, 116, 22), n=0.03, mat=9)
    _putw(m, sl, surf & body & core, (238, 180, 42), n=0.04, mat=9)
    _putw(m, sl, surf & body & core & (v > 2.2 - u * 0.05) & (u < 12), (252, 218, 96), n=0.03, mat=9)


def sparkle(m, side, face, x, z, r=2.4, col=(240, 214, 255)):
    a0, a1 = (face - 1.2, face + 0.6) if side > 0 else (-face - 0.6, -face + 1.2)
    sl, X, Y, Z = _win(m, x - r - 1, x + r + 1, a0, a1, z - r - 1, z + r + 1)
    du, dv = np.abs(X - x), np.abs(Z - z)
    star = ((du < 0.6) & (dv < r)) | ((dv < 0.6) & (du < r)) | ((du < 1.0) & (dv < 1.0))
    star |= (np.abs(du - dv) < 0.5) & (du < r * 0.5)
    surf = (m.m[sl] > 0) & (side * Y > face - 1.2)
    _putw(m, sl, surf & star, col, n=0.03, mat=9)


def feather(m, pts, rmax, col, tipcol, seed):
    """One long carnival feather along the curve through `pts` (quadratic
    Bezier: base, bend, tip): thin quill at the base, widest past the middle,
    tapering to a drooping tip that is lighter; ragged barbs on the edge."""
    p0, p1, p2 = (np.asarray(p, float) for p in pts)
    n = 12
    ts = np.linspace(0.0, 1.0, n + 1)
    curve = [(1 - t) ** 2 * p0 + 2 * (1 - t) * t * p1 + t * t * p2 for t in ts]
    prof = [0.5 + rmax * np.sin(np.pi * min(1.0, t * 1.08) ** 0.8) ** 0.9 for t in ts]
    for i in range(n):
        a, b = curve[i], curve[i + 1]
        r0, r1 = prof[i], prof[i + 1]
        rr = max(r0, r1)
        lo, hi = np.minimum(a, b) - rr - 1, np.maximum(a, b) + rr + 1
        sl, X, Y, Z = _win(m, lo[0], hi[0], lo[1], hi[1], lo[2], hi[2])
        d = b - a
        L2 = max(float(d @ d), 1e-9)
        t = np.clip(((X - a[0]) * d[0] + (Y - a[1]) * d[1] + (Z - a[2]) * d[2]) / L2, 0, 1)
        q = (X - a[0] - t * d[0]) ** 2 + (Y - a[1] - t * d[1]) ** 2 + (Z - a[2] - t * d[2]) ** 2
        rad = r0 + (r1 - r0) * t
        inside = q <= rad * rad
        hv = ihash(np.floor(X * 2), np.floor(Y * 2), np.floor(Z * 2), seed=seed + i)
        inside &= ~((q > (rad * 0.6) ** 2) & (hv < 0.38))
        tip = ts[i] >= 0.66
        _putw(m, sl, inside, tipcol if tip else col, n=0.14, mat=8)
        _putw(m, sl, inside & (q < 0.3) & (ts[i] < 0.5), tuple(int(c * 0.75) for c in col), n=0.05, mat=8)


def plume(m, base, cols, n, length, seed, rmax=2.4, spread=(1.0, 1.0)):
    """A crown of long feathers rising from `base` and curving outwards with
    drooping tips (the drawings' plumes), in the colours `cols`."""
    rng = np.random.default_rng(seed)
    base = np.asarray(base, float)
    for i in range(n):
        az = 2 * np.pi * (i + 0.5) / n + rng.uniform(-0.25, 0.25)
        out = np.array([np.cos(az) * spread[0], np.sin(az) * spread[1], 0.0])
        L = length * rng.uniform(0.85, 1.1)
        rise = rng.uniform(0.42, 0.78)
        p1 = base + out * L * 0.18 + np.array([0, 0, L * rise])
        p2 = base + out * L * (0.62 + 0.25 * (1 - rise)) + np.array([0, 0, L * (rise * 0.82)])
        col = cols[i % len(cols)]
        tipcol = tuple(int(min(255, c * 1.1 + 26)) for c in col)
        feather(m, (base, p1, p2), rmax * rng.uniform(0.85, 1.1), col, tipcol, seed * 31 + i)
    # a few upright feathers in the middle
    for i in range(3):
        az = rng.uniform(0, 2 * np.pi)
        out = np.array([np.cos(az), np.sin(az), 0.0]) * 0.2
        L = length * rng.uniform(0.9, 1.05)
        p1 = base + np.array([0, 0, L * 0.6]) + out * L * 0.2
        p2 = base + np.array([0, 0, L * 0.95]) + out * L * 0.6
        col = cols[(i + 1) % len(cols)]
        tipcol = tuple(int(min(255, c * 1.1 + 26)) for c in col)
        feather(m, (base, p1, p2), rmax, col, tipcol, seed * 37 + i)


def bulb_pole(m, x, y, z0, z1, cols, phase):
    """Silver post with a string of round coloured bulbs (lit)."""
    m.seg((x, y, z0), (x, y, z1), 0.5, SILVER, n=0.02, mat=6)
    for i, z in enumerate(np.arange(z0 + 3.8, z1 + 0.5, 4.3)):
        c = cols[(i + phase) % len(cols)]
        ellw(m, x, y, z, 1.9, 1.9, 1.9, c, n=0.02, mat=10, emit=True)
        ellw(m, x + 0.6, y + 0.6, z + 0.7, 0.7, 0.7, 0.7, (255, 246, 226), n=0, mat=10, emit=True)


def truck_wheels(m, xs, hw, r, zc, dual):
    X, Y, Z = m.X, m.Y, m.Z
    for wx in xs:
        sl, Xs, Ys, Zs = _win(m, wx - r - 1, wx + r + 1, -hw - 1, hw + 1, 0, zc + r + 1)
        rr = np.sqrt((Xs - wx) ** 2 + (Zs - zc) ** 2)
        ay = np.abs(Ys)
        inner = hw - (8.0 if dual else 5.2)
        tyre = (rr < r) & (ay > inner) & (ay < hw)
        tyre &= ~((rr > r - 1.0) & ((ay > hw - 0.6) | (ay < inner + 0.6)))
        if dual:
            tyre &= ~((np.abs(ay - (hw - 4.0)) < 0.35) & (rr > r - 2.0))
        _putw(m, sl, tyre, (34, 34, 36), n=0.05, mat=4)
        face = (ay > hw - 0.9) & (ay < hw + 0.2)
        _putw(m, sl, face & (rr < r * 0.62), (132, 134, 136), n=0.04, mat=4)
        _putw(m, sl, face & (rr < r * 0.62) & (rr > r * 0.52), (84, 86, 88), n=0.03, mat=4)
        ang = np.arctan2(Zs - zc, Xs - wx)
        _putw(m, sl, face & (rr > r * 0.28) & (rr < r * 0.44) & (np.cos(ang * 8) > 0.6), (50, 50, 50), n=0, mat=4)
        _putw(m, sl, (ay > hw - 1.4) & (ay < hw + 0.7) & (rr < r * 0.2), (70, 70, 70), n=0.02, mat=4)


def trio(seed=41):
    """Trio eletrico, 12.0 x 2.6 m, front along +x (A_trio): white cab-over
    cab, black speaker body with a tall front speaker tower, purple banner with
    a gold carnival mask and sparkles, rear woofer block, top deck with silver
    railing, poles of coloured bulbs and three feather plumes; six axles."""
    m = Model(-108, -30, 0, 100, 30, 112, seed)
    X, Y, Z = m.X, m.Y, m.Z
    white = (232, 228, 214)
    hw, chw = 20.4, 19.6
    # chassis: rails, dark underbody, rear bumper
    boxw(m, -95, -11, 10, 92, -7, 15, BLACK, n=0.03, mat=3)
    boxw(m, -95, 7, 10, 92, 11, 15, BLACK, n=0.03, mat=3)
    boxw(m, -96, -17, 12, 58, 17, 19.2, (40, 40, 42), n=0.03, mat=3)
    boxw(m, -97.4, -19, 10, -95.2, 19, 14, (44, 44, 46), n=0.03, mat=3)
    # body: black cabinet box, silver rails and posts
    boxw(m, -96, -hw, 19, 58, hw, 56, SPK, n=0.04, mat=3)
    boxw(m, -96.4, -hw - 0.4, 18.2, 58.2, hw + 0.4, 20.2, SILVER, n=0.03, mat=6)
    boxw(m, -96.4, -hw - 0.4, 54.4, 42.4, hw + 0.4, 56.4, SILVER, n=0.03, mat=6)
    for sd in (-1, 1):
        y0, y1 = (hw - 0.6, hw + 0.5) if sd > 0 else (-hw - 0.5, -hw + 0.6)
        for px in (-95.4, -34, 24, 42, 57.4):
            boxw(m, px - 0.8, y0, 19, px + 0.8, y1, 56.4, SILVER, n=0.03, mat=6)
        y0, y1 = (hw - 1.4, hw + 0.5) if sd > 0 else (-hw - 0.5, -hw + 1.4)
        boxw(m, -96.4, y0, 19, -95.4, y1, 56.4, SILVER, n=0.03, mat=6)
    # front speaker tower behind the cab (rises above the deck)
    boxw(m, 42, -hw, 56, 58, hw, 70, SPK, n=0.04, mat=3)
    boxw(m, 41.6, -hw - 0.4, 69.0, 58.4, hw + 0.4, 70.6, SILVER, n=0.03, mat=6)
    boxw(m, 42.6, -hw + 0.8, 69.4, 57.4, hw - 0.8, 70.8, SPK, n=0.04, mat=3)
    # banner panels (both sides)
    for sd in (-1, 1):
        y0, y1 = (hw - 0.2, hw + 0.3) if sd > 0 else (-hw - 0.3, -hw + 0.2)
        boxw(m, -33.2, y0, 20.2, 23.2, y1, 54.4, (106, 44, 152), n=0.06, mat=9)
    m.stain((150, 84, 204), amount=0.55, freq=0.12, lo=0.55, hi=0.8, mats=[9], seed=5)
    m.stain((70, 26, 110), amount=0.5, freq=0.16, lo=0.6, hi=0.82, mats=[9], seed=9)
    for sd in (-1, 1):
        face = hw + 0.3
        for (sx, sz, sr) in ((-28, 49, 2.4), (-25, 25, 2.2), (17, 50, 2.6), (16, 25, 2.2), (-5, 51.5, 1.6),
                             (-5, 24.5, 1.8), (-30, 37, 1.6), (20, 38, 1.6), (-16, 24, 1.3), (7, 24, 1.3)):
            sparkle(m, sd, face, sx, sz, sr)
        carnival_mask(m, sd, face, -5.0, 37.0, 1.4)
        # front section: two stacked horn cabinets, tower column of speakers
        horn(m, sd, hw, 33.0, 29.0, 7.4, 7.0)
        horn(m, sd, hw, 33.0, 46.0, 7.4, 7.0)
        for zz in (26.5, 38.5, 50.0, 63.0):
            speaker(m, "y", sd, hw, 50.0, zz, 5.4)
        # rear section: 2 x 2 woofers, a column of small speakers each side
        for wx in (-52.0, -74.5):
            for wz in (29.0, 45.5):
                speaker(m, "y", sd, hw, wx, wz, 7.6)
        for zz in (26.0, 37.5, 49.0):
            speaker(m, "y", sd, hw, -40.0, zz, 3.4)
            speaker(m, "y", sd, hw, -89.0, zz, 3.4)
        boxw(m, -63.6, sd * hw - 0.6, 20, -62.6, sd * hw + 0.6, 54.4, (58, 58, 62), n=0.02, mat=3)
        boxw(m, -85.4, sd * hw - 0.6, 20, -84.4, sd * hw + 0.6, 54.4, (58, 58, 62), n=0.02, mat=3)
        boxw(m, 25, sd * hw - 0.6, 37.2, 41, sd * hw + 0.6, 38.0, (58, 58, 62), n=0.02, mat=3)
    # rear face: 2 x 2 woofers, tail lamps, plate
    for wy in (-9.5, 9.5):
        for wz in (29.5, 45.5):
            speaker(m, "x", -1, 96, wy, wz, 7.2)
    for sd in (-1, 1):
        boxw(m, -97.6, sd * 16.5 - 2.6, 14.4, -95.6, sd * 16.5 + 2.6, 17.6, ev.TAIL, n=0.03, mat=3, emit=True)
    boxw(m, -97.8, -3.5, 10.6, -97.2, 3.5, 13.4, (206, 204, 192), n=0.02, mat=3)
    # tower front face (above the cab roof): two speakers
    for wy in (-9.5, 9.5):
        speaker(m, "x", 1, 58, wy, 61.5, 6.0)
    # deck: grey floor, rear speaker stack, plume pedestal
    boxw(m, -95.6, -hw + 0.4, 55.6, 41.6, hw - 0.4, 56.4, (70, 70, 74), n=0.04, mat=3)
    boxw(m, -95.6, -18, 56, -74, 18, 70, SPK, n=0.04, mat=3)
    boxw(m, -96.0, -18.4, 69.0, -73.6, 18.4, 70.6, SILVER, n=0.03, mat=6)
    boxw(m, -95.0, -17.2, 69.4, -74.6, 17.2, 70.8, SPK, n=0.04, mat=3)
    for sd in (-1, 1):
        speaker(m, "y", sd, 18, -84.8, 62.8, 5.4)
    for wy in (-8.6, 8.6):
        speaker(m, "x", -1, 95.6, wy, 62.8, 5.4)
    boxw(m, 1, -4.6, 56, 15, 4.6, 62, SPK, n=0.04, mat=3)
    # railing with poles of bulbs along both deck edges
    cols = [(176, 64, 236), (246, 74, 190), (255, 150, 40), (255, 214, 70)]
    for sd in (-1, 1):
        yy = sd * (hw - 1.2)
        m.seg((-73.5, yy, 63.2), (41.5, yy, 63.2), 0.45, SILVER, n=0.02, mat=6)
        m.seg((-73.5, yy, 70.6), (41.5, yy, 70.6), 0.45, SILVER, n=0.02, mat=6)
        for i, px in enumerate(np.arange(37.0, -73.0, -11.0)):
            bulb_pole(m, px, yy, 56.2, 71.5, cols, i + (0 if sd > 0 else 2))
    # feather plumes: front (purple, magenta, yellow), middle (pink), rear (orange, purple)
    plume(m, (50, 0, 70.4), [(150, 60, 200), (232, 56, 160), (250, 196, 40), (236, 92, 182)], 14, 40.0, seed + 1,
          rmax=4.0, spread=(0.6, 0.72))
    plume(m, (8, 0, 61.6), [(240, 70, 170), (214, 50, 150), (250, 120, 196)], 13, 37.0, seed + 2,
          rmax=3.8, spread=(0.7, 0.72))
    plume(m, (-84, 0, 70.4), [(250, 150, 30), (252, 204, 50), (150, 66, 204), (244, 120, 30)], 14, 40.0, seed + 3,
          rmax=4.0, spread=(0.55, 0.72))
    # cab: white cab-over shell, rounded edges
    sl, Xs, Ys, Zs = _win(m, 59, 96.5, -chw - 0.5, chw + 0.5, 14, 51)
    r = 3.2
    dx = np.maximum(np.maximum(59 + r - Xs, Xs - (96 - r)), 0)
    dy = np.maximum(np.abs(Ys) - (chw - r), 0)
    dz = np.maximum(Zs - (50 - r), 0)
    shell = (Xs > 59) & (Xs < 96) & (np.abs(Ys) < chw) & (Zs > 15) & (Zs < 50)
    shell &= (np.minimum(dx, 9) ** 2 + dy ** 2 + dz ** 2) <= r * r + 0.3
    _putw(m, sl, shell, white, n=0.04, mat=1)
    # wheel arch in the cab sides, black arch trim
    rr = np.sqrt((X - 78) ** 2 + (Z - 8.6) ** 2)
    arch = (rr < 10.4) & (np.abs(Y) > 11.5) & (X > 64) & (X < 93)
    m.cut(arch & (m.m == 1))
    m.put((rr >= 10.4) & (rr < 11.6) & (Z > 9.5) & (Z < 19.5) & (np.abs(Y) > 15.0) & (np.abs(Y) < chw + 0.3)
          & (m.m == 1), (40, 40, 42), n=0.03, mat=3)
    # windscreen (recessed, dark glass with a sky highlight), wipers
    sl, Xs, Ys, Zs = _win(m, 93, 97, -chw, chw, 32, 48)
    ws = (np.abs(Ys) < 17.0) & (Zs > 32.5) & (Zs < 46.6) & (Xs > 95.0)
    m.m[sl][ws] = 0
    glass = (np.abs(Ys) < 17.0) & (Zs > 32.5) & (Zs < 46.6) & (Xs > 94.0) & (Xs <= 95.0)
    hl = (np.abs((Zs - 32.5) - (Ys + 17.0) * 0.55 - 6.0) < 1.4) | (np.abs((Zs - 32.5) - (Ys + 17.0) * 0.55 + 4.0) < 0.8)
    _putw(m, sl, glass, (58, 72, 86), n=0.03, mat=7)
    _putw(m, sl, glass & hl, (118, 138, 152), n=0.02, mat=7)
    for wy in (-9.0, 4.0):
        m.seg((95.2, wy - 6.5, 33.6), (95.2, wy + 5.5, 34.6), 0.35, BLACK, n=0.02, mat=3)
    # front: grille slats, square headlamps, amber corners, bumper, steps
    sl, Xs, Ys, Zs = _win(m, 94, 97, -11, 11, 19, 31)
    gr = (Xs > 95.0) & (np.abs(Ys) < 10.0) & (Zs > 19.6) & (Zs < 30.2)
    _putw(m, sl, gr, (30, 30, 32), n=0.03, mat=3)
    _putw(m, sl, gr & (np.floor(Zs * 0.75) % 2 == 0) & (np.abs(Ys) < 9.2), (74, 74, 76), n=0.03, mat=3)
    for sd in (-1, 1):
        boxw(m, 94.8, sd * 14.0 - 3.2, 19.6, 96.6, sd * 14.0 + 3.2, 25.0, (150, 150, 146), n=0.02, mat=6)
        boxw(m, 95.2, sd * 14.0 - 2.5, 20.3, 96.8, sd * 14.0 + 2.5, 24.3, ev.HEAD, n=0.02, mat=6, emit=True)
        boxw(m, 94.6, sd * 18.3 - 1.4, 20.0, 96.4, sd * 18.3 + 1.4, 24.6, AMBER, n=0.02, mat=6, emit=True)
        boxw(m, 87.0, sd * chw - 1.2, 25.4, 93.4, sd * chw + 0.4, 27.0, AMBER, n=0.02, mat=6, emit=True)
    boxw(m, 93.0, -chw - 0.2, 12.0, 97.6, chw + 0.2, 18.6, (66, 66, 68), n=0.03, mat=3)
    boxw(m, 96.6, -chw, 12.0, 97.8, chw, 13.6, (36, 36, 38), n=0.03, mat=3)
    for sd in (-1, 1):
        y0, y1 = (chw - 2.0, chw + 0.6) if sd > 0 else (-chw - 0.6, -chw + 2.0)
        boxw(m, 64.0, y0, 9.0, 74.0, y1, 15.4, (40, 40, 42), n=0.03, mat=3)
        boxw(m, 64.0, y0 - sd * 0.0, 11.6, 74.0, y1, 12.4, (120, 120, 120), n=0.02, mat=6)
    # cab sides: door window, seams, handle, big black mirrors on arms
    for sd in (-1, 1):
        y0, y1 = (chw - 1.0, chw + 0.5) if sd > 0 else (-chw - 0.5, -chw + 1.0)
        sl, Xs, Ys, Zs = _win(m, 74, 93, y0, y1, 31, 48)
        win_ = (Xs > 76.0) & (Xs < 91.0) & (Zs > 32.5) & (Zs < 46.0)
        m.m[sl][win_ & (sd * Ys > chw - 0.5)] = 0
        _putw(m, sl, win_ & (sd * Ys <= chw - 0.5) & (sd * Ys > chw - 1.0), (58, 72, 86), n=0.03, mat=7)
        _putw(m, sl, win_ & (sd * Ys <= chw - 0.5) & (sd * Ys > chw - 1.0)
              & (np.abs((Zs - 32.5) - (Xs - 76.0) * 0.9 - 2.0) < 1.2), (118, 138, 152), n=0.02, mat=7)
        for sx in (74.0, 92.4):
            boxw(m, sx - 0.3, y0, 16.0, sx + 0.3, y1, 47.0, (150, 148, 140), n=0.02, mat=1, paint=True)
        boxw(m, 77.0, y0, 29.6, 80.0, y1 + sd * 0.3, 30.6, (60, 60, 62), n=0.02, mat=3)
        m.seg((90.0, sd * (chw - 0.5), 43.5), (92.5, sd * (chw + 3.0), 43.0), 0.45, BLACK, n=0.02, mat=3)
        m.seg((90.0, sd * (chw - 0.5), 32.0), (92.5, sd * (chw + 3.0), 32.5), 0.4, BLACK, n=0.02, mat=3)
        boxw(m, 91.0, sd * (chw + 3.6) - 1.4, 30.0, 93.6, sd * (chw + 3.6) + 1.4, 44.0, BLACK, n=0.03, mat=3)
    # roof marker lamps (blue, like the drawing)
    for my in (-8.0, -4.0, 0.0, 4.0, 8.0):
        ellw(m, 94.4, my, 49.8, 0.9, 0.9, 0.8, (110, 170, 255), n=0.02, mat=10, emit=True)
    # orange/black striped step under the banner, mud flaps
    for sd in (-1, 1):
        y0, y1 = (hw - 1.4, hw + 0.6) if sd > 0 else (-hw - 0.6, -hw + 1.4)
        sl, Xs, Ys, Zs = _win(m, -30, 16, y0, y1, 7, 14)
        st = (Xs > -29.0) & (Xs < 15.0) & (Zs > 7.6) & (Zs < 13.2)
        _putw(m, sl, st, (30, 30, 30), n=0.03, mat=3)
        _putw(m, sl, st & (np.floor((Xs + Zs) * 0.28) % 2 == 0) & (Zs > 8.2) & (Zs < 12.6), (240, 136, 30), n=0.04, mat=3)
        for fx in (17.0, -86.0):
            boxw(m, fx - 0.5, y0, 3.0, fx + 0.5, y1, 15.0, (28, 28, 30), n=0.03, mat=3)
    # wheels: front axle under the cab, tandem behind it, tridem at the rear
    truck_wheels(m, (78.0,), chw, 8.6, 8.6, dual=False)
    truck_wheels(m, (40.0, 24.0, -40.0, -56.0, -72.0), hw, 8.6, 8.6, dual=True)
    # weathering: dirty white cab with rust spots, dust low on everything
    rust_dots(m, seed + 7, 0.010, streak=3, col=(128, 76, 40), mats=(1,))
    m.stain((176, 160, 128), amount=0.35, freq=0.18, lo=0.55, hi=0.8, mats=[1], seed=4)
    grime_low(m, seed, 0.3, height=14.0)
    return m, 12.0, 2.6


def render_model(name, m, k, slice_len=48, margin=10):
    """Sprite of model `m` at heading k (0..31). Models up to 100 voxels long
    render in one piece exactly like env_vehicles; longer ones (the trio) in
    overlapping slices along x composited by depth, then the edge darkening
    and the outline are applied to the composite as render() would."""
    theta = np.radians(k * 360.0 / ev.HEADINGS)
    nx = m.shape[0] // R
    if nx <= 100:
        return trim(render(rotate_any(m, theta), outline="full", sky_t=12, smooth_n=2))
    x0 = int(m.org[0])
    x1 = x0 + nx
    parts = []
    for a in range(x0, x1, slice_len):
        b = min(a + slice_len, x1)
        lo, hi = max(x0, a - margin), min(x1, b + margin)
        i0, i1 = (lo - x0) * R, (hi - x0) * R
        mm = (m.m[i0:i1] > 0).astype(np.uint8) * 2
        core = mm[(a - lo) * R:(b - lo) * R]
        core[core > 0] = 1
        sub = transformed(m, mm, m.c[i0:i1], m.e[i0:i1], (lo, m.org[1], m.org[2]), m.seed)
        rot = rotate_any(sub, theta)
        del sub
        spr = render(rot, outline=None, inner=0, sky_t=12, smooth_n=2, only=[1])
        del rot
        if spr.depth is not None and spr.rgba[..., 3].any():
            parts.append(spr)
    pad = 4
    left = max(p.anchor[0] for p in parts) + pad
    top = max(p.anchor[1] for p in parts) + pad
    W = max(p.rgba.shape[1] - p.anchor[0] for p in parts) + left + pad
    H = max(p.rgba.shape[0] - p.anchor[1] for p in parts) + top + pad
    img = np.zeros((H, W, 3))
    alpha = np.zeros((H, W), bool)
    depth = np.full((H, W), -10 ** 9, np.int64)
    for p in parts:
        ox, oy = left - p.anchor[0], top - p.anchor[1]
        h, w = p.rgba.shape[:2]
        a = p.rgba[..., 3] > 0
        d = np.where(a, p.depth, -10 ** 9)
        reg = depth[oy:oy + h, ox:ox + w]
        win_ = a & (d > reg)
        img[oy:oy + h, ox:ox + w][win_] = p.rgba[..., :3][win_]
        alpha[oy:oy + h, ox:ox + w] |= a
        reg[win_] = d[win_]
    # internal edges: darken the far pixel next to a much nearer one
    dk = np.zeros((H, W), bool)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        nbd = np.roll(np.roll(depth, dy, 0), dx, 1)
        nba = np.roll(np.roll(alpha, dy, 0), dx, 1)
        dk |= alpha & nba & (nbd - depth > 5 * R)
    img[dk] *= 0.62
    add = np.zeros((H, W), bool)
    acc = np.zeros((H, W, 3))
    cnt = np.zeros((H, W))
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        na = np.roll(np.roll(alpha, dy, 0), dx, 1)
        nc = np.roll(np.roll(img, dy, 0), dx, 1)
        mk = (~alpha) & na
        add |= mk
        acc[mk] += nc[mk]
        cnt[mk] += 1
    img[add] = acc[add] / cnt[add][:, None] * 0.32
    alpha |= add
    rgba = np.dstack([np.clip(img, 0, 255).astype(np.uint8), alpha * 255]).astype(np.uint8)
    # keep the box on the logical pixel grid like render(): anchor multiple of HD
    sx, sy = (-left) % HD, (-top) % HD
    if sx or sy:
        rgba = np.pad(rgba, ((sy, 0), (sx, 0), (0, 0)))
        left, top = left + sx, top + sy
    return trim(Sprite(rgba, (left, top)))


def build_group(names):
    """Render the named models at all headings like env_vehicles.build_vehicles
    (render_model keeps the original models' pixels identical).
    Returns ([((name, k), rgba)], {name: {length, width, frames}})."""
    items, meta = [], {}
    for name in names:
        m, L, W = ev.MODELS[name]()
        frames = []
        for k in range(ev.HEADINGS):
            spr = render_model(name, m, k)
            items.append(((name, k), spr.rgba))
            frames.append((spr.anchor, spr.rgba.shape))
        del m
        meta[name] = {"length": L, "width": W, "frames": frames}
    return items, meta


# --------------------------------------------------------------------------
# registration (ids are the lead's contract)
# --------------------------------------------------------------------------
BR = {
    "popular_branco": lambda: popular((220, 214, 198), 31),
    "popular_vermelho": lambda: popular((182, 50, 36), 32),
    "popular_azul": lambda: popular((46, 72, 138), 33),
    "perua_azul": lambda: perua((52, 116, 184), (226, 222, 208), 34, v_front=True),
    "perua_laranja": lambda: perua((214, 110, 38), (232, 222, 200), 35, v_front=False),
    "perua_creme": lambda: perua((216, 200, 164), (232, 226, 210), 36, v_front=True),
    "moto_vermelha": lambda: moto((196, 42, 30), 37, accent=(48, 86, 160)),
    "moto_preta": lambda: moto((40, 44, 56), 38, decal=(150, 152, 160), accent=(96, 100, 112),
                               fender=(176, 176, 178)),
    "moto_azul": lambda: moto((40, 82, 180), 39, decal=(232, 232, 228), accent=(200, 204, 214)),
    "moto_entrega": lambda: moto((196, 46, 34), 40, decal=(226, 112, 44), accent=(196, 46, 34),
                                 tank_col=(74, 82, 100), side_col=(196, 46, 34), bau=(198, 48, 36)),
    "trio_eletrico": lambda: trio(41),
}

for _name, _fn in BR.items():
    ev.MODELS[_name] = _fn
    GROUP[_name] = "br"
