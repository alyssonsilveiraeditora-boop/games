"""Walls, windows, doors, barricades, fences and wall-wear overlays.

Every piece is a voxel model built for orientation `n` (wall on the tile's
north edge, x = 0..16 voxels, centred on y = 0, 0.125 m thick, 2.5 m tall)
and mirrored across x = y for `w`. Large faces are textured per pixel from a
32 x 80 texel facade image (1 texel = 1/32 m = exactly one screen pixel on the
wall face), so mortar joints and siding laps are crisp 1px lines. The facade
base is shared by every piece of a material (periodic along the wall) so
neighbouring segments join without seams.
"""
import numpy as np

from env_kit import (Model, fbm2, ihash, render, place, smooth, transpose_xy, vnoise2a)

FW, FH = 80, 112
AX, AY = 40, 92
WALL_H = 40          # voxels (2.5 m)
TU, TV = 32, 80      # facade texels per tile: the unit the patterns are written in
F = 2                # HD (v0.6): samples per facade texel side
NU, NV = TU * F, TV * F   # size of the sampled facade arrays

# U, V: facade texel coordinates of each sample (steps of 1/F). Patterns test
# them with ==, % and //: an "== k" line is one sample (1/F texel) thin, a
# range keeps its width; hsh() hashes samples, so grain is F times finer.
U, V = np.meshgrid(np.arange(NU) / F, np.arange(NV) / F, indexing="ij")
UM = (U + 0.5 / F) / TU      # metres along wall (periodic over 1)
VM = (V + 0.5 / F) / TU      # metres up


def C(*rgb):
    return np.array(rgb, np.float64)


def mixc(a, b, t):
    t = np.asarray(t, np.float64)
    return a * (1 - t[..., None]) + b * t[..., None]


def hsh(*a, s=0):
    return ihash(*[np.floor(np.asarray(x, np.float64) * F) for x in a], seed=s)


# --------------------------------------------------------------------------
# facade textures
# --------------------------------------------------------------------------
def weather(T, seed, ext=True, moss=True, streaks=True):
    g = fbm2(UM, VM, 4, 3, seed + 1)
    base = np.clip(1 - V / 22.0, 0, 1) ** 1.6
    T = T * (1 - (0.3 if ext else 0.16) * base * (0.6 + 0.6 * g))[..., None]
    if ext and moss:
        mz = (V < 9) & (fbm2(UM, VM, 6, 3, seed + 2) > 0.52 + V * 0.012)
        mc = C(60, 74, 40) * (0.8 + 0.4 * hsh(U, V, s=seed + 3))[..., None]
        T = np.where(mz[..., None], mixc(T, mc, 0.75 * np.ones(T.shape[:2])), T)
    if streaks:
        colstr = smooth(vnoise2a(UM, VM, 16, 1, seed + 4), 0.45, 0.85)
        length = 14 + 40 * hsh(U // 2 % 16, s=seed + 5)
        fall = np.clip(1 - (TV - 1 - V) / length, 0, 1)
        T = T * (1 - (0.22 if ext else 0.1) * colstr * fall * (0.7 + 0.3 * vnoise2a(UM, VM, 32, 8, seed + 6)))[..., None]
    blot = smooth(fbm2(UM, VM, 3, 3, seed + 7), 0.6, 0.8)
    T = T * (1 - 0.12 * blot)[..., None]
    return T


def tex_brick(base, mortar, seed):
    r = V // 3
    within = V % 3
    off = (r % 2) * 4
    bu = (U + off) % TU
    bi = bu // 8
    tone = hsh(r, bi, s=seed)
    col = C(*base) * (0.8 + 0.34 * tone)[..., None]
    burnt = hsh(r, bi, s=seed + 9) > 0.88
    col = np.where(burnt[..., None], col * C(0.72, 0.7, 0.76), col)
    pale = hsh(r, bi, s=seed + 10) > 0.93
    col = np.where(pale[..., None], col * C(1.12, 1.1, 1.04), col)
    col = col * np.where(within >= 2, 1.07, 0.97)[..., None]
    col = col * (0.95 + 0.1 * hsh(U, V, s=seed + 2))[..., None]
    mort = (within == 0) | (bu % 8 == 0)
    mc = C(*mortar) * (0.85 + 0.25 * hsh(U, V, s=seed + 3))[..., None]
    T = np.where(mort[..., None], mc, col)
    chip = (hsh(r, bi, s=seed + 11) > 0.965) & ~mort
    T = np.where(chip[..., None], T * 0.72, T)
    return T


def tex_siding(paint, seed):
    within = V % 6
    row = V // 6
    col = C(*paint) * (0.93 + 0.1 * hsh(row, U // 16 + row, s=seed))[..., None]
    shade = np.interp(within, np.arange(6) + 0.25, [1.08, 1.0, 0.98, 0.95, 0.86, 0.58])
    col = col * shade[..., None]
    joint = (U == (hsh(row, s=seed + 1) * 31).astype(int)) & (within < 5)
    col = np.where(joint[..., None], col * 0.7, col)
    # peeling paint exposing grey wood
    peel = fbm2(UM, VM, 5, 4, seed + 2) > 0.7
    wood = C(112, 104, 92) * (0.8 + 0.2 * hsh(U, V, s=seed + 3))[..., None] * shade[..., None]
    col = np.where(peel[..., None], wood, col)
    edge = peel & ~(np.roll(peel, 1, 1) & np.roll(peel, -1, 1))
    col = np.where(edge[..., None], col * 1.12, col)
    col = col * (0.96 + 0.07 * hsh(U, V, s=seed + 4))[..., None]
    return col


def tex_plaster(base, seed, style="plain", trim=(96, 70, 50)):
    b = C(*base)
    col = b * (0.92 + 0.1 * fbm2(UM, VM, 4, 4, seed))[..., None]
    col = col * (0.97 + 0.05 * hsh(U, V, s=seed + 1))[..., None]
    if style == "wallpaper":
        stripe = (U % 8) < 2
        col = np.where(stripe[..., None], col * 0.9, col)
        dot = ((U % 8) == 5) & ((V % 6) == 3)
        col = np.where(dot[..., None], col * 0.86, col)
    if style == "twotone":
        low = V < 38
        col = np.where(low[..., None], C(84, 106, 92) * (0.93 + 0.08 * hsh(U, V, s=seed + 2))[..., None], col)
        col = np.where(((V >= 38) & (V < 40))[..., None], C(58, 70, 62), col)
    # skirting board
    sk = V < 5
    tc = C(*trim) * np.where(V == 4, 1.15, np.where(V == 0, 0.7, 1.0))[..., None]
    col = np.where(sk[..., None], tc * (0.95 + 0.08 * hsh(U, V, s=seed + 3))[..., None], col)
    # scuffs above the skirting, water stains from the top
    sc = (V >= 5) & (V < 12) & (fbm2(UM, VM, 8, 2, seed + 4) > 0.62)
    col = np.where(sc[..., None], col * 0.86, col)
    ws = smooth(fbm2(UM, VM, 3, 3, seed + 5), 0.62, 0.72) * (V > 50)
    ring = (np.abs(fbm2(UM, VM, 3, 3, seed + 5) - 0.66) < 0.012) & (V > 50)
    col = col * (1 - 0.14 * ws)[..., None] * C(1.0, 0.98, 0.94)
    col = np.where(ring[..., None], col * C(0.8, 0.74, 0.66), col)
    return col


def tex_concrete(seed):
    r = V // 8
    off = (r % 2) * 8
    bu = (U + off) % TU
    bi = bu // 16
    col = C(122, 120, 114) * (0.88 + 0.18 * hsh(r, bi, s=seed))[..., None]
    col = col * (0.9 + 0.16 * hsh(U, V, s=seed + 1))[..., None]
    pit = hsh(U, V, s=seed + 2) > 0.94
    col = np.where(pit[..., None], col * 0.74, col)
    joint = (V % 8 == 0) | (bu % 16 == 0)
    col = np.where(joint[..., None], C(92, 90, 86), col)
    return col


def tex_metal(seed):
    ph = U % 4
    rib = np.interp(ph, [0, 1, 2, 3, 4], [1.1, 1.0, 0.72, 0.86, 1.1])
    col = C(90, 98, 102) * rib[..., None]
    col = col * (0.95 + 0.06 * hsh(U, V, s=seed))[..., None]
    lap = V == 40
    col = np.where(lap[..., None], col * 0.55, col)
    bolt = ((V == 41) | (V == 77) | (V == 3)) & (U % 8 == 1)
    col = np.where(bolt[..., None], C(150, 150, 146), col)
    # rust running down from bolts and up from the ground
    rs = vnoise2a(UM, VM, 8, 1, seed + 3)
    down = np.zeros_like(UM)
    for vb in (41, 77):
        dv = vb - V
        down = np.maximum(down, ((U % 8 >= 1) & (U % 8 < 3)) * (dv > 0) * np.clip(1 - dv / (8 + 18 * rs), 0, 1))
    rust_c = C(112, 62, 36) * (0.8 + 0.3 * hsh(U, V, s=seed + 4))[..., None]
    col = mixc(col, rust_c * rib[..., None], np.clip(0.8 * down, 0, 1))
    low = smooth(fbm2(UM, VM, 6, 3, seed + 5) - V / 30.0, 0.2, 0.45)
    col = mixc(col, rust_c * rib[..., None], 0.85 * low)
    return col


def tex_plank(seed):
    row = V // 8
    within = V % 8
    gapw = 1 + (hsh(row, s=seed) > 0.6)
    col = C(112, 96, 76) * (0.8 + 0.32 * hsh(row, s=seed + 1))[..., None]
    grain = vnoise2a(UM, VM, 3, 40, seed + 2)
    col = col * (0.86 + 0.22 * grain)[..., None]
    col = col * (0.95 + 0.08 * hsh(U, V, s=seed + 3))[..., None]
    gap = within < gapw
    col = np.where(gap[..., None], C(26, 22, 20), col)
    col = np.where((within == gapw)[..., None], col * 0.82, col)
    end = (hsh(row, s=seed + 4) * 32).astype(int)
    seam = (U == end) & ~gap
    col = np.where(seam[..., None], C(36, 30, 26), col)
    nail = (((U - end) % TU == 2) | ((U - end) % TU == 30)) & ((within == 3) | (within == 6))
    col = np.where(nail[..., None], C(58, 56, 54), col)
    knot = (hsh(U // 2, V // 2, s=seed + 5) > 0.985) & ~gap
    col = np.where(knot[..., None], col * 0.6, col)
    return col


def tex_log(seed):
    """Horizontal round logs with pale chinking between them (player-built, v0.4)."""
    h = 6
    r = V // h
    w = V % h
    f = (w + 0.5) / h
    roundness = np.sin(np.pi * f)
    col = C(98, 74, 52) * (0.8 + 0.28 * hsh(r, s=seed))[..., None]
    col = col * (0.6 + 0.52 * roundness)[..., None]
    grain = vnoise2a(UM, VM, 2, 60, seed + 2)
    col = col * (0.86 + 0.22 * grain)[..., None]
    col = col * (0.95 + 0.08 * hsh(U, V, s=seed + 3))[..., None]
    chink = w == 0
    col = np.where(chink[..., None], C(124, 116, 96) * (0.8 + 0.3 * hsh(U, V, s=seed + 4))[..., None], col)
    knot = (hsh(U // 2, r, s=seed + 5) > 0.95) & (w >= 2) & (w <= 3)
    col = np.where(knot[..., None], col * 0.55, col)
    check = (hsh(r, s=seed + 6) > 0.55) & (w == 3) & (vnoise2a(UM, VM, 4, 1, seed + 7) > 0.62)
    col = np.where(check[..., None], col * 0.6, col)
    return col


def tex_stone(seed):
    """Dry-laid rubble stone in uneven courses with dark mortar (player-built, v0.4)."""
    rng = np.random.default_rng(seed)
    row = np.zeros(TV, int)
    top = np.zeros(TV, int)
    hgt = np.zeros(TV, int)
    v0, i = 0, 0
    while v0 < TV:
        hh = int(rng.integers(7, 11))
        for v in range(v0, min(v0 + hh, TV)):
            row[v], top[v], hgt[v] = i, v - v0, hh
        v0 += hh
        i += 1
    vi = V.astype(int)
    R, W, Hh = row[vi], top[vi], hgt[vi]
    n = 3 + (hsh(R, s=seed + 1) > 0.5).astype(int)
    off = (hsh(R, s=seed + 2) * TU).astype(int)
    pos = (U - off) % TU
    seg = TU / n
    k = np.floor(pos / seg).astype(int)
    fu = pos - k * seg
    tone = hsh(R, k, s=seed + 3)
    col = C(128, 124, 116) * (0.72 + 0.36 * tone)[..., None]
    warm = hsh(R, k, s=seed + 4) > 0.7
    col = np.where(warm[..., None], col * C(1.06, 1.0, 0.9), col)
    col = np.where((W == 1)[..., None], col * 1.12, col)
    col = np.where((W == Hh - 1)[..., None], col * 0.78, col)
    col = np.where((fu < 2)[..., None], col * 1.06, col)
    col = col * (0.9 + 0.16 * hsh(U, V, s=seed + 5))[..., None]
    mort = (W == 0) | (fu < 1)
    col = np.where(mort[..., None], C(78, 74, 68) * (0.85 + 0.2 * hsh(U, V, s=seed + 6))[..., None], col)
    return col


MATERIALS = {
    # name: (facade fn, cap, trim, sill, curtain/blind style, exterior)
    "brick_red": (lambda s: tex_brick((122, 60, 46), (124, 118, 104), s), (84, 50, 42), (164, 158, 142), (136, 130, 118), ("curtain", (150, 138, 112)), True),
    "brick_gray": (lambda s: tex_brick((106, 104, 100), (138, 134, 124), s), (76, 74, 72), (72, 58, 48), (124, 122, 116), ("curtain", (110, 58, 50)), True),
    "siding_white": (lambda s: tex_siding((172, 170, 158), s), (74, 72, 68), (186, 184, 172), (168, 164, 150), ("curtain", (78, 90, 108)), True),
    "siding_blue": (lambda s: tex_siding((84, 100, 114), s), (64, 70, 76), (174, 172, 162), (160, 156, 144), ("curtain", (158, 148, 122)), True),
    "siding_green": (lambda s: tex_siding((86, 102, 82), s), (62, 70, 60), (170, 166, 150), (156, 152, 138), ("curtain", (126, 98, 78)), True),
    "siding_yellow": (lambda s: tex_siding((158, 140, 90), s), (80, 74, 58), (176, 172, 160), (160, 156, 144), ("curtain", (80, 96, 76)), True),
    "plaster_beige": (lambda s: tex_plaster((166, 150, 122), s, "wallpaper", (92, 66, 46)), (120, 110, 94), (96, 70, 50), (110, 82, 58), ("curtain", (112, 82, 60)), False),
    "plaster_green": (lambda s: tex_plaster((150, 162, 140), s, "twotone", (60, 62, 60)), (104, 112, 100), (150, 150, 140), (150, 150, 140), ("blinds", (158, 156, 146)), False),
    "plaster_white": (lambda s: tex_plaster((174, 170, 158), s, "plain", (146, 142, 132)), (124, 122, 114), (150, 146, 136), (150, 146, 136), ("blinds", (172, 170, 162)), False),
    "concrete": (lambda s: tex_concrete(s), (90, 88, 84), (84, 88, 90), (118, 116, 110), ("blinds", (140, 140, 134)), True),
    "metal_shop": (lambda s: tex_metal(s), (62, 66, 70), (70, 74, 78), (84, 88, 90), ("grime", (0, 0, 0)), True),
    "plank": (lambda s: tex_plank(s), (70, 60, 48), (88, 72, 54), (98, 82, 62), ("plastic", (0, 0, 0)), True),
}
MAT_ORDER = list(MATERIALS)
# v0.4 player-built wall materials. Kept out of MAT_ORDER and drawn after every
# older frame (seeds 2000+) so the look of all existing walls stays unchanged.
BUILT_MATERIALS = {
    "log": (lambda s: tex_log(s), (64, 50, 38), (80, 62, 44), (92, 72, 52), ("plastic", (0, 0, 0)), True),
    "stone": (lambda s: tex_stone(s), (96, 94, 88), (88, 70, 52), (122, 118, 110), ("curtain", (120, 100, 72)), True),
}
MATERIALS.update(BUILT_MATERIALS)


def facade(mat, seed):
    fn, cap, trim, sill, curt, ext = MATERIALS[mat]
    T = fn(seed)
    moss = mat.startswith("brick") or mat in ("concrete", "plank", "siding_green", "siding_white", "log", "stone")
    T = weather(T, seed + 50, ext=ext, moss=moss, streaks=True)
    return T


# piece decals ----------------------------------------------------------------
def draw_crack(T, rng, start, length, dark=0.45, light=1.12):
    """Random-walk crack in facade texels, painted one sample thin."""
    u, v = start
    T = T.copy()
    for _ in range(length):
        nu = u + rng.choice([-1, 0, 0, 1])
        nv = v - rng.choice([0, 1, 1])
        for k in range(F):                 # the step, one sample at a time
            fu = u + (nu - u) * k / F
            fv = v + (nv - v) * k / F
            iu, iv = int(round(fu * F)) % NU, int(np.clip(round(fv * F), 0, NV - 1))
            T[iu, iv] *= dark
            if iu + 1 < NU and iv - 1 >= 0:
                T[iu + 1, iv - 1] *= light
        u, v = nu, nv
        if rng.random() < 0.15 and 1 < u < TU - 2:
            T = draw_crack(T, rng, (u, v), length // 3, dark, light)
            length //= 2
    return T


def bullet_holes(T, rng, n, umin=4, umax=28, vmin=20, vmax=66):
    T = T.copy()
    for _ in range(n):
        u, v = rng.integers(umin, umax) * F, rng.integers(vmin, vmax) * F
        ring = (np.abs(np.arange(-F - 1, F + 2))[:, None] + np.abs(np.arange(-F - 1, F + 2))[None, :]) <= F + 1
        T[u - F - 1:u + F + 2, v - F - 1:v + F + 2][ring] *= 1.18
        T[u - F // 2:u + F - F // 2, v - F // 2:v + F - F // 2] = C(26, 24, 22)
    return T


def sill_streaks(T, u0, u1, vtop, rng):
    T = T.copy()
    vt = vtop * F
    for u in range(u0 * F, u1 * F):
        L = int(rng.integers(6, 22)) * F
        for v in range(max(0, vt - L), vt):
            T[u, v] *= 1 - 0.25 * (v - (vt - L)) / L
    return T


# glass / curtain texture --------------------------------------------------------
def tex_glass(style, curtain, trim, seed, u0=6, u1=26, v0=30, v1=64, mun_v=None):
    """2D glass appearance over the opening (texel coords)."""
    rng = np.random.default_rng(seed)
    ins = C(30, 36, 40)
    sky = C(96, 112, 116)
    t = np.clip((V - v0) / max(1, (v1 - v0)), 0, 1)
    col = mixc(ins, sky, 0.55 * t ** 1.5)
    if style == "curtain":
        cc = C(*curtain)
        mid = (v0 + v1) * 0.55
        wv = 4 + 3.0 * np.abs(V - mid) / (v1 - v0) * 2
        left = U < u0 + wv
        right = U >= u1 - wv
        fold = np.interp(U % 3, [0, 1, 2, 3], [1.0, 0.78, 0.9, 1.0])
        curt = cc * fold[..., None] * (0.92 + 0.1 * hsh(U, V, s=seed))[..., None]
        m = left | right
        col = np.where(m[..., None], mixc(curt * 0.8, ins, 0.25 * np.ones(V.shape)), col)
        valance = V >= v1 - 4
        col = np.where(valance[..., None], cc * np.choose((V % 2).astype(int), [0.8, 0.95])[..., None] * 0.8, col)
    elif style == "blinds":
        cc = C(*curtain)
        sl = np.choose((V % 2).astype(int), [0.66, 1.0])
        bl = cc * sl[..., None] * 0.8
        lift = v0 + 6 + int(rng.integers(0, 8))
        missing = (hsh(V, s=seed) > 0.85)
        tilt = (U - u0) // 5 % 2 == (V // 2 % 2)
        m = (V >= lift) & ~(missing & tilt)
        col = np.where(m[..., None], bl, col)
    elif style == "grime":
        g = fbm2(UM, VM, 6, 3, seed)
        col = mixc(col, C(70, 66, 54), 0.6 * smooth(g, 0.35, 0.7))
        paper = (U > u0 + 3) & (U < u0 + 11) & (V > v0 + 6) & (V < v0 + 18)
        col = np.where(paper[..., None], C(150, 144, 124) * (0.85 + 0.2 * hsh(U, V // 2, s=seed + 3))[..., None], col)
    elif style == "plastic":
        g = fbm2(UM, VM, 5, 3, seed)
        col = mixc(C(110, 112, 104), C(140, 140, 130), g) * (0.9 + 0.1 * hsh(U, V, s=seed))[..., None]
        wr = vnoise2a(UM, VM, 12, 3, seed + 1) > 0.65
        col = np.where(wr[..., None], col * 0.82, col)
    # reflections: two diagonal light bands + dirt at the bottom
    d = (U - u0) + (V - v0) * 0.8
    band = ((d % 23) < 2) | (((d + 5) % 23) < 1)
    if style != "plastic":
        col = np.where(band[..., None], mixc(col, C(160, 178, 176), 0.6 * np.ones(V.shape)), col)
    col = col * (1 - 0.25 * np.clip(1 - (V - v0) / 8.0, 0, 1))[..., None]
    if style not in ("plastic",):
        mun = (U >= (u0 + u1) // 2 - 1) & (U < (u0 + u1) // 2 + 1)
        mv = (v0 + v1) // 2 if mun_v is None else mun_v
        mh = (V >= mv) & (V < mv + 2)
        col = np.where((mun | mh)[..., None], C(*trim) * 0.9, col)
    return col


def broken_keep(seed, u0=6, u1=26, v0=30, v1=64):
    rng = np.random.default_rng(seed)
    du = np.minimum(U - u0, u1 - 1 - U)
    dv = np.minimum(V - v0, v1 - 1 - V)
    # triangular spikes along each edge
    def spikes(pos, n):
        k = np.arange(n + 2)
        amp = rng.uniform(0, 9, n + 2) * (rng.random(n + 2) > 0.3)
        xp = k * 5.0
        return np.interp(pos, xp, amp)
    a_v = spikes(V - v0, (v1 - v0) // 5 + 1)
    a_v2 = spikes(V - v0 + 2.5, (v1 - v0) // 5 + 1)
    a_u = spikes(U - u0, (u1 - u0) // 5 + 1)
    a_u2 = spikes(U - u0 + 2.5, (u1 - u0) // 5 + 1)
    left = (U - u0) < a_v
    right = (u1 - 1 - U) < a_v2
    bot = (V - v0) < a_u * 0.8
    top = (v1 - 1 - V) < a_u2
    return left | right | bot | top


# --------------------------------------------------------------------------
# geometry
# --------------------------------------------------------------------------
M_BODY, M_TRIM, M_GLASS, M_MISC, M_LEAF = 1, 2, 3, 4, 10


def base_wall(mat, seed, zmax=WALL_H, ymax=3):
    _, cap, trim, sill, curt, ext = MATERIALS[mat]
    m = Model(0, -1, 0, 16, ymax, WALL_H + 1, seed)
    m.box(0, -1, 0, 16, 1, zmax, cap, n=0.06, mat=M_BODY)
    return m


def add_window(m, mat, state, seed):
    _, cap, trim, sill, curt, ext = MATERIALS[mat]
    m.cutbox(2, -1, 14, 14, 1, 33)
    # frame ring (full thickness) and protruding sill
    for (x0, x1, z0, z1) in ((2, 3, 14, 33), (13, 14, 14, 33), (2, 14, 14, 15), (2, 14, 32, 33)):
        m.box(x0, -1, z0, x1, 1, z1, trim, n=0.05, mat=M_TRIM)
    m.box(1, -1, 13, 15, 2, 14, sill, n=0.06, mat=M_TRIM)
    if state == "open":
        m.box(3, -1, 24, 13, 0, 32, (0, 0, 0), n=0, mat=M_GLASS)
        m.box(3, 0, 23, 13, 1, 24, trim, n=0.04, mat=M_TRIM)      # raised lower sash rail
        m.box(3, 0, 24, 13, 1, 31, (0, 0, 0), n=0, mat=M_GLASS)
        m.box(3, 0, 30, 13, 1, 31, trim, n=0.04, mat=M_TRIM)
        m.box(3, -1, 24, 13, 0, 25, trim, n=0.04, mat=M_TRIM)      # meeting rail of upper sash
    else:
        m.box(3, -1, 15, 13, 0, 32, (0, 0, 0), n=0, mat=M_GLASS)
    if state == "broken":
        rng = np.random.default_rng(seed)
        # torn curtain hanging in the hole + glass bits on the sill
        style, cc = MATERIALS[mat][4]
        if style == "curtain":
            for x in range(3, 7):
                bottom = 17 + int(rng.integers(0, 6)) + (x - 3) * 2
                m.box(x, -1, bottom, x + 1, 0, 32, tuple(np.array(cc) * (0.85 if x % 2 else 0.7)), n=0.05, mat=M_MISC)
        sill_top = (m.Z > 13) & (m.Z < 14) & (m.Y > -1) & (m.Y < 2) & (m.X > 1) & (m.X < 15)
        bits = sill_top & (m.rng.random(m.shape) > 0.72)
        m.put(bits, (150, 168, 166), n=0.1, mat=M_TRIM)


def add_door_frame(m, mat):
    _, cap, trim, sill, curt, ext = MATERIALS[mat]
    m.cutbox(1, -1, 0, 15, 1, 34)
    m.box(0, -1, 0, 1, 2, 35, trim, n=0.05, mat=M_TRIM)
    m.box(15, -1, 0, 16, 2, 35, trim, n=0.05, mat=M_TRIM)
    m.box(0, -1, 34, 16, 2, 35, trim, n=0.05, mat=M_TRIM)


def wall_piece(mat, piece, orient, seed):
    """Return (Model, tex dict) for a wall piece."""
    _, cap, trim, sill, (style, cc), ext = MATERIALS[mat]
    order = MAT_ORDER.index(mat) if mat in MAT_ORDER else 20 + list(BUILT_MATERIALS).index(mat)
    mseed = order * 1000 + 77
    T = facade(mat, mseed)
    rng = np.random.default_rng(seed)
    m = base_wall(mat, seed)
    G = None
    if piece.startswith("window"):
        state = {"window": "closed", "window_open": "open", "window_broken": "broken"}[piece]
        add_window(m, mat, state, seed)
        T = sill_streaks(T, 4, 7, 26, rng)
        T = sill_streaks(T, 25, 28, 26, rng)
        G = tex_glass(style, cc, trim, mseed + 5)
        keep = broken_keep(seed + 3) if state == "broken" else None
        if state == "broken" and ext:
            T = bullet_holes(T, rng, 3)
    elif piece == "door_frame":
        add_door_frame(m, mat)
        T = T.copy()
        # hand grime around the opening
        hg = (V > 20) & (V < 50) & ((U < 4) | (U > 27)) & (fbm2(UM, VM, 8, 2, seed) > 0.5)
        T = np.where(hg[..., None], T * 0.86, T)
        keep = None
    else:
        keep = None
    tex = {M_BODY: facade_sampler(T, orient)}
    if G is not None:
        tex[M_GLASS] = glass_sampler(G, orient, keep)
    if orient == "w":
        m = transpose_xy(m)
    return m, tex


def _uv(P, orient):
    u = P["x"] if orient == "n" else P["y"]
    ut = np.clip(np.floor(u * 2 * F).astype(int), 0, NU - 1)
    vt = np.clip(np.floor(P["z"] * 2 * F).astype(int), 0, NV - 1)
    return ut, vt


def facade_sampler(T, orient):
    def fn(P):
        ut, vt = _uv(P, orient)
        rgb = T[ut, vt]
        rgb = np.where((P["f"] == 0)[:, None], P["c"], rgb)
        return rgb, None
    return fn


def glass_sampler(G, orient, keep=None):
    def fn(P):
        ut, vt = _uv(P, orient)
        rgb = G[ut, vt]
        k = None if keep is None else keep[ut, vt]
        return rgb, k
    return fn


# ---- door leaves -----------------------------------------------------------------
def leaf_pattern(kind, seed):
    """Colour per (a, b) on a 14 x 34 door leaf + material id per cell."""
    rng = np.random.default_rng(seed)
    A, B = np.meshgrid(np.arange(14), np.arange(34), indexing="ij")
    mat = np.full(A.shape, M_LEAF)
    if kind == "wood":
        base = C(92, 62, 42)
        col = base * (0.88 + 0.16 * vnoise2a(A / 14, B / 34, 7, 3, seed))[..., None]
        pan = np.zeros(A.shape, bool)
        for a0, a1 in ((2, 6), (8, 12)):
            for b0, b1 in ((3, 12), (14, 22), (24, 31)):
                pan |= (A >= a0) & (A < a1) & (B >= b0) & (B < b1)
        border = pan & ~(np.roll(pan, 1, 0) & np.roll(pan, -1, 0) & np.roll(pan, 1, 1) & np.roll(pan, -1, 1))
        col = np.where(pan[..., None], col * 1.08, col)
        col = np.where(border[..., None], col * 0.72, col)
        knob = C(150, 124, 70)
    elif kind == "white":
        col = C(174, 170, 156) * (0.96 + 0.05 * hsh(A, B, s=seed))[..., None]
        pan = ((A >= 2) & (A < 12) & (((B >= 4) & (B < 15)) | ((B >= 18) & (B < 31))))
        border = pan & ~(np.roll(pan, 1, 0) & np.roll(pan, -1, 0) & np.roll(pan, 1, 1) & np.roll(pan, -1, 1))
        col = np.where(border[..., None], col * 0.8, col)
        grime = (B < 6) | ((np.abs(A - 11) < 3) & (np.abs(B - 16) < 4))
        col = np.where(grime[..., None], col * 0.84, col)
        chip = hsh(A, B, s=seed + 2) > 0.96
        col = np.where(chip[..., None], C(110, 90, 68), col)
        knob = C(168, 166, 160)
    elif kind == "metal":
        col = C(82, 94, 92) * (0.95 + 0.06 * hsh(A, B, s=seed))[..., None]
        win = (A >= 4) & (A < 10) & (B >= 23) & (B < 30)
        gl = C(40, 52, 56) * np.where(((A + B) % 3 == 0), 1.6, 1.0)[..., None]
        col = np.where(win[..., None], gl, col)
        frame = ((A == 3) | (A == 10)) & (B >= 22) & (B < 31) | ((B == 22) | (B == 30)) & (A >= 3) & (A <= 10)
        col = np.where(frame[..., None], C(60, 66, 66), col)
        rust = smooth(fbm2(A / 14, B / 34, 4, 3, seed + 1) - B / 40.0, 0.25, 0.45)
        col = mixc(col, C(110, 64, 38), 0.8 * rust)
        plate = (A >= 9) & (A < 12) & (B >= 14) & (B < 19)
        col = np.where(plate[..., None], C(130, 132, 128), col)
        knob = C(150, 150, 146)
    elif kind == "glass":
        fr = (A < 2) | (A >= 12) | (B < 3) | (B >= 31)
        g = C(48, 66, 70) * (1 + 0.5 * np.clip((B - 3) / 28, 0, 1))[..., None]
        band = ((A + B) % 17 < 2)
        g = np.where(band[..., None], C(140, 160, 158), g)
        crack = np.zeros(A.shape, bool)
        a, b = 9.0, 26.0
        for _ in range(16):
            crack[int(a) % 14, int(b) % 34] = True
            a += rng.uniform(-0.5, 0.9)
            b -= rng.uniform(0.6, 1.2)
        g = np.where(crack[..., None], C(170, 186, 182), g)
        col = np.where(fr[..., None], C(126, 130, 128) * (0.95 + 0.06 * hsh(A, B, s=seed))[..., None], g)
        bar = (B == 16) & (A >= 2) & (A < 12)
        col = np.where(bar[..., None], C(156, 158, 154), col)
        mat = np.where(fr | bar, M_LEAF, M_LEAF + 1)
        knob = None
    else:  # plank (player-built)
        pw = np.array([0, 3, 7, 10, 14])
        pi = np.searchsorted(pw, A, side="right") - 1
        col = C(112, 96, 76) * (0.8 + 0.3 * hsh(pi, s=seed))[..., None]
        col = col * (0.88 + 0.2 * vnoise2a(A / 14, B / 34, 4, 3, seed + 1))[..., None]
        seam = np.isin(A, pw[1:-1])
        col = np.where(seam[..., None], col * 0.55, col)
        brace = (np.abs(B - 6) < 1.5) | (np.abs(B - 27) < 1.5) | (np.abs(B - (6 + (A * 21 / 13))) < 1.2)
        col = np.where(brace[..., None], C(96, 80, 62) * 1.1, col)
        nail = brace & (hsh(A, B, s=seed + 3) > 0.8)
        col = np.where(nail[..., None], C(54, 52, 50), col)
        knob = C(120, 104, 76)
    col = col * (0.96 + 0.06 * hsh(A, B, s=seed + 9))[..., None]
    return col, mat, knob


def add_leaf(m, kind, state, seed, hinge=1, width=14, height=34, layer=-1, knob_at=(11, 16)):
    col, mat, knob = leaf_pattern(kind, seed)
    col = col[:width, :height]
    mat = mat[:width, :height]
    A, B = np.meshgrid(np.arange(width), np.arange(height), indexing="ij")
    if state == "closed":
        xs, ys = hinge + A, np.full(A.shape, layer)
    else:
        xs, ys = np.full(A.shape, hinge), layer + 1 + A
    m.setv(xs.ravel(), ys.ravel(), B.ravel(), col.reshape(-1, 3), mat.ravel())
    if knob is not None:
        ka, kb = knob_at
        if state == "closed":
            m.box(hinge + ka, layer + 1, kb, hinge + ka + 1, layer + 2, kb + 1, tuple(knob), n=0, mat=M_LEAF)
        else:
            m.box(hinge + 1, layer + 1 + ka, kb, hinge + 2, layer + 2 + ka, kb + 1, tuple(knob), n=0, mat=M_LEAF)


def door_sprite(kind, orient, state, seed):
    m = base_wall("plaster_white", seed, ymax=16)
    add_door_frame(m, "plaster_white")
    add_leaf(m, kind, state, seed)
    if orient == "w":
        m = transpose_xy(m)
    spr = render(m, outline=None, sky_t=3, only=(M_LEAF, M_LEAF + 1))
    return spr


# ---- barricades ------------------------------------------------------------------
PLANKS = [(24, 7), (16, -9), (30, 4), (10, -5)]


def barricade(orient, n, seed, metal=False):
    m = Model(-1, -1, 0, 17, 4, WALL_H + 1, seed)
    rng = np.random.default_rng(seed)
    if metal:
        X, Z = m.X, m.Z
        sheet = (X > 0) & (X < 16) & (Z > 4) & (Z < 36 - 0.25 * X / 4) & (m.Y > 1) & (m.Y < 2)
        rib = np.floor(X) % 2 == 0
        col = lambda x, y, z: np.where((np.floor(x) % 2 == 0)[:, None], np.array([[96, 100, 100]]), np.array([[74, 78, 80]]))
        m.put(sheet, col, n=0.05, mat=M_MISC)
        m.stain((112, 64, 38), 0.8, 0.25, 0.55, 0.75, seed=2)
        edge = sheet & ((X < 1) | (X > 15) | (Z < 6))
        m.put(edge, (104, 62, 38), n=0.1, mat=M_MISC)
        for bx in (1.5, 14.5):
            for bz in (8.5, 31.5):
                m.box(bx - 0.5, 2, bz - 0.5, bx + 0.5, 3, bz + 0.5, (150, 150, 146), n=0, mat=M_MISC)
    else:
        for k in range(n):
            vc, ang = PLANKS[k]
            th = np.radians(ang)
            layer = 1 + (k % 2)
            X, Z = m.X - 8, m.Z - vc
            along = X * np.cos(th) + Z * np.sin(th)
            across = -X * np.sin(th) + Z * np.cos(th)
            L = 9.2
            pl = (np.abs(along) < L) & (np.abs(across) < 1.5) & (m.Y > layer) & (m.Y < layer + 1)
            tone = 0.82 + 0.3 * rng.random()
            base = np.array([118, 100, 78]) * tone
            m.put(pl, tuple(base), n=0.12, mat=M_MISC)
            nails = pl & (np.abs(np.abs(along) - (L - 1.5)) < 0.6) & (np.abs(across) < 0.6)
            m.put(nails, (56, 54, 52), n=0, mat=M_MISC)
            ends = pl & (np.abs(along) > L - 0.8)
            m.put(ends, tuple(base * 0.75), n=0.05, mat=M_MISC)
    if orient == "w":
        m = transpose_xy(m)
    return render(m, outline="full", sky_t=3)


# ---- fences ------------------------------------------------------------------------
def fence(kind, orient, seed, gate=None):
    m = Model(0, -1, 0, 16, 16, 32, seed)
    rng = np.random.default_rng(seed)
    if kind == "wood":
        m.box(0, -1, 0, 2, 1, 20, (84, 70, 56), n=0.08, mat=M_MISC, grain=2)
        m.box(0, -1, 20, 2, 1, 21, (70, 60, 50), n=0.05, mat=M_MISC)
        m.box(2, -1, 4, 16, 0, 6, (90, 76, 60), n=0.08, mat=M_MISC, grain=0)
        m.box(2, -1, 13, 16, 0, 15, (90, 76, 60), n=0.08, mat=M_MISC, grain=0)
        if gate is None:
            for bx in range(2, 16, 2):
                h = 18 - (1 if rng.random() < 0.3 else 0)
                if rng.random() < 0.08:
                    continue
                tone = 0.78 + 0.3 * rng.random()
                m.box(bx, 0, 1, bx + 2, 1, h, tuple(np.array([118, 104, 86]) * tone), n=0.1, mat=M_MISC, grain=2)
                m.box(bx, 0, 1, bx + 1, 1, h, tuple(np.array([118, 104, 86]) * tone * 1.06), n=0.08, mat=M_MISC, grain=2)
        else:
            m.cutbox(2, -1, 0, 16, 0, 20)
            gate_leaf(m, gate, rng)
        m.grime(0.25, 6, 0.1)
        m.stain((70, 84, 46), 0.6, 0.3, 0.62, 0.8, zmax=5)
    elif kind == "picket":
        m.box(0, -1, 0, 2, 1, 18, (168, 166, 156), n=0.06, mat=M_MISC)
        m.box(2, -1, 3, 16, 0, 5, (150, 148, 138), n=0.06, mat=M_MISC)
        m.box(2, -1, 11, 16, 0, 13, (150, 148, 138), n=0.06, mat=M_MISC)
        for bx in range(3, 16, 4):
            m.box(bx, 0, 1, bx + 2, 1, 15, (172, 170, 160), n=0.05, mat=M_MISC)
            m.box(bx, 0, 15, bx + 1, 1, 16, (172, 170, 160), n=0.05, mat=M_MISC)
        m.stain((112, 104, 92), 0.9, 0.35, 0.6, 0.72, seed=5)
        m.grime(0.3, 7, 0.08)
    elif kind == "chain":
        m.cyl(0.5, 0, 1.1, 0, 30, (120, 124, 122), n=0.06, mat=M_MISC)
        m.box(0, 0, 0, 1, 1, 30, (128, 132, 130), n=0.05, mat=M_MISC)
        m.box(0, -1, 30, 1, 1, 31, (100, 104, 102), n=0, mat=M_MISC)
        m.box(1, 0, 28, 16, 1, 29, (126, 130, 128), n=0.04, mat=M_MISC)
        X, Z = np.floor(m.X).astype(int), np.floor(m.Z).astype(int)
        mesh = (((X + Z) % 3 == 0) | ((X - Z) % 3 == 0)) & (m.X > 1) & (m.Z > 1) & (m.Z < 28) & (m.Y > 0) & (m.Y < 1)
        m.put(mesh, (116, 120, 118), n=0.1, mat=M_MISC)
        m.box(1, 0, 1, 16, 1, 2, (100, 104, 102), n=0.05, mat=M_MISC)
        m.stain((108, 66, 42), 0.7, 0.3, 0.62, 0.78, seed=4)
    if orient == "w":
        m = transpose_xy(m)
    return render(m, outline="full" if kind != "chain" else None, sky_t=4)


def gate_leaf(m, state, rng):
    """Board gate (x 2..15) with a Z brace; hinge on the post at x=2."""
    for a in range(0, 13):
        tone = 0.85 + 0.2 * ihash(a // 2, seed=3)
        c = np.array([116, 100, 80]) * tone
        if state == "closed":
            m.box(2 + a, 0, 1, 3 + a, 1, 17, tuple(c), n=0.08, mat=M_MISC, grain=2)
        else:
            m.box(2, 1 + a, 1, 3, 2 + a, 17, tuple(c), n=0.08, mat=M_MISC, grain=2)
    bc = (96, 80, 62)
    for z0 in (3, 13):
        if state == "closed":
            m.box(2, 1, z0, 15, 2, z0 + 2, bc, n=0.06, mat=M_MISC, grain=0)
        else:
            m.box(3, 1, z0, 4, 14, z0 + 2, bc, n=0.06, mat=M_MISC, grain=1)
    for a in range(0, 13):
        z = 4 + a * 9 / 12.0
        if state == "closed":
            m.box(2 + a, 1, z, 3 + a, 2, z + 2, bc, n=0.06, mat=M_MISC)
        else:
            m.box(3, 1 + a, z, 4, 2 + a, z + 2, bc, n=0.06, mat=M_MISC)
    lx = (13, 9) if state == "closed" else None
    if lx:
        m.box(13, 1, 9, 15, 2, 10, (70, 70, 70), n=0, mat=M_MISC)


# ---- wear overlays --------------------------------------------------------------------
def overlay(kind, orient, idx, seed):
    rng = np.random.default_rng(seed)
    A = np.zeros((NU, NV), bool)
    col = np.zeros((NU, NV, 3))
    if kind == "crack":
        T = np.ones((NU, NV, 3)) * 100
        T2 = draw_crack(T, rng, (rng.integers(10, 22), 66 - idx * 10), 46 + idx * 10, 0.3, 1.3)
        dark = T2[..., 0] < 90
        light = T2[..., 0] > 110
        A = dark | light
        col = np.where(dark[..., None], C(30, 28, 26), C(150, 146, 136) * 0.9)
        if idx == 1:   # spalled patch around the crack
            sp = (fbm2(UM, VM, 6, 3, seed) > 0.62) & (V > 20) & (V < 60) & (U > 4) & (U < 28)
            edge = sp & ~(np.roll(sp, 1, 0) & np.roll(sp, -1, 0) & np.roll(sp, 1, 1) & np.roll(sp, -1, 1))
            A |= sp
            col = np.where(sp[..., None] & ~dark[..., None], C(96, 92, 84) * (0.9 + 0.2 * hsh(U, V, s=seed))[..., None], col)
            col = np.where(edge[..., None], C(58, 54, 50), col)
    else:
        cx, cy = rng.integers(10, 22), rng.integers(30, 50)
        d = np.sqrt((U - cx) ** 2 + ((V - cy) * 1.2) ** 2)
        n = fbm2(UM, VM, 8, 3, seed)
        core = d + (n - 0.5) * 10 < 5 + idx * 2
        spat = (hsh(U, V, s=seed) > 0.9) & (d < 14) | (hsh(U // 2, V // 2, s=seed + 1) > 0.95) & (d < 18)
        drips = np.zeros_like(core)
        for k in range(5 + idx * 3):
            du = int(cx + rng.integers(-6, 7))
            L = int(rng.integers(6, 24))
            top = int(cy + rng.integers(-3, 3))
            drips[(du % TU) * F, max(0, (top - L) * F):top * F] = True
        if idx == 1:   # smeared hand trail
            sm = (np.abs(V - (cy - 4 - 0.5 * (U - cx))) < 2.5) & (U > cx - 2) & (U < cx + 12) & (n > 0.4)
            core |= sm
        A = core | spat | drips
        col = C(92, 14, 16) * (0.8 + 0.35 * hsh(U, V, s=seed + 2))[..., None]
        col = np.where((core & (n > 0.55))[..., None], C(62, 8, 10), col)
    m = base_wall("plaster_white", seed)
    long_face = 1 if orient == "n" else 2

    def fn(P):
        ut, vt = _uv(P, orient)
        keep = A[ut, vt] & (P["f"] == long_face)
        return col[ut, vt], keep
    if orient == "w":
        m = transpose_xy(m)
    return render(m, tex={M_BODY: fn}, outline=None, inner=0, ao=0, sky_t=0, hilite=1.0)


# --------------------------------------------------------------------------
# build all
# --------------------------------------------------------------------------
def frame_of(spr):
    out, clipped = place(spr, FW, FH, AX, AY)
    assert clipped == 0, "wall sprite clipped"
    return out


def build_walls():
    frames = []
    seed = 500
    for mat in MAT_ORDER:
        for o in ("n", "w"):
            for piece in ("plain", "window", "window_open", "window_broken", "door_frame"):
                seed += 1
                m, tex = wall_piece(mat, piece, o, seed)
                spr = render(m, tex=tex, outline="top", sky_t=3)
                frames.append(("%s_%s_%s" % (mat, o, piece), frame_of(spr)))
    for kind in ("wood", "white", "metal", "glass", "plank"):
        for o in ("n", "w"):
            for st in ("closed", "open"):
                seed += 1
                frames.append(("door_%s_%s_%s" % (kind, o, st), frame_of(door_sprite(kind, o, st, 900 + len(frames)))))
    for o in ("n", "w"):
        for k in range(1, 5):
            frames.append(("barricade_%s_%d" % (o, k), frame_of(barricade(o, k, 1300 + k))))
        frames.append(("barricade_metal_%s" % o, frame_of(barricade(o, 0, 1310, metal=True))))
    for o in ("n", "w"):
        frames.append(("fence_wood_%s" % o, frame_of(fence("wood", o, 1400))))
        frames.append(("fence_picket_%s" % o, frame_of(fence("picket", o, 1401))))
        frames.append(("fence_chain_%s" % o, frame_of(fence("chain", o, 1402))))
        frames.append(("fence_wood_%s_gate_closed" % o, frame_of(fence("wood", o, 1400, gate="closed"))))
        frames.append(("fence_wood_%s_gate_open" % o, frame_of(fence("wood", o, 1400, gate="open"))))
    for o in ("n", "w"):
        for i in range(2):
            frames.append(("crack_%s_%d" % (o, i), frame_of(overlay("crack", o, i, 1500 + i))))
            frames.append(("blood_wall_%s_%d" % (o, i), frame_of(overlay("blood", o, i, 1600 + i))))
    seed = 2000
    for mat in BUILT_MATERIALS:
        for o in ("n", "w"):
            for piece in ("plain", "window", "window_open", "window_broken", "door_frame"):
                seed += 1
                m, tex = wall_piece(mat, piece, o, seed)
                spr = render(m, tex=tex, outline="top", sky_t=3)
                frames.append(("%s_%s_%s" % (mat, o, piece), frame_of(spr)))
    return frames
