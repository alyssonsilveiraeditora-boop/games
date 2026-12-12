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
    frames += build_walls_br()      # v0.9, appended after every older frame
    return frames


# ==========================================================================
# v0.9 Brazilian regions: favela house walls (exposed tijolo baiano and
# painted reboco), metro car sides and cab fronts, iron bar fences and gates,
# pichação overlays, concrete corner pillars with rebar stubs and window
# bars. Everything is appended after the older frames (seeds 3000+, facade
# seeds 30077+), so every existing frame keeps its look and its index.
# ==========================================================================
import env_br_text as _txt

BR_BASE = 12          # texels: rough grey concrete base band of favela walls
BR_BEAM = 72          # texels: the concrete ring beam (cinta) starts here
BRICK_ROW = 6         # texels per course (5 brick + 1 mortar)
BRICKS_PER_M = 3      # tijolo baiano ~29 cm long + joint


def _brick_cells(seed, v0=BR_BASE, v1=BR_BEAM):
    """Per-sample course/brick ids and in-brick coordinates of a stretcher
    bond of big ceramic blocks between texel rows v0 and v1."""
    r = np.floor((V - v0) / BRICK_ROW)
    within = (V - v0) - r * BRICK_ROW
    off = (r % 2) * (TU / (2 * BRICKS_PER_M))
    bu = (U + off) % TU
    pos = bu * BRICKS_PER_M / TU
    bi = np.floor(pos)
    fu = (pos - bi) * TU / BRICKS_PER_M          # texels from the brick's left joint
    inside = (V >= v0) & (V < v1)
    return r, bi, within, fu, inside


def tex_tijolo(seed):
    """Exposed tijolo baiano: big orange ceramic blocks in stretcher bond with
    thick grey mortar and squeezed-out joints, a grey concrete ring beam on
    top and a rough grey concrete base band (the favela houses of the
    reference sheets)."""
    r, bi, within, fu, inside = _brick_cells(seed)
    tone = hsh(r, bi, s=seed)
    col = C(178, 88, 50) * (0.84 + 0.28 * tone)[..., None]
    red = hsh(r, bi, s=seed + 9) > 0.8
    col = np.where(red[..., None], col * C(0.86, 0.74, 0.74), col)
    pale = hsh(r, bi, s=seed + 10) > 0.9
    col = np.where(pale[..., None], col * C(1.1, 1.12, 1.08), col)
    # bevel: lit top course of texels, dark bottom and right end
    col = col * np.where(within >= BRICK_ROW - 1.5, 1.1, np.where(within < 1.5, 0.84, 1.0))[..., None]
    col = col * np.where(fu > TU / BRICKS_PER_M - 1.5, 0.88, 1.0)[..., None]
    col = col * (0.93 + 0.12 * hsh(U, V, s=seed + 2))[..., None]
    mort = (within < 1) | (fu < 1)
    mc = C(150, 146, 136) * (0.84 + 0.24 * hsh(U, V, s=seed + 3))[..., None]
    T = np.where(mort[..., None], mc, col)
    # mortar squeezed out of the joints in blobs (nobody tooled these joints)
    blob = (within < 2.0) & (hsh(np.floor(U / 2), r, s=seed + 4) > 0.8)
    T = np.where(blob[..., None], mc * 1.04, T)
    chip = (hsh(r, bi, s=seed + 11) > 0.94) & ~mort & (fbm2(UM, VM, 8, 2, seed + 12) > 0.55)
    T = np.where(chip[..., None], T * 0.72, T)
    # concrete base band and ring beam
    conc = C(138, 134, 126) * (0.86 + 0.2 * fbm2(UM, VM, 6, 3, seed + 5))[..., None]
    conc = conc * (0.9 + 0.16 * hsh(U, V, s=seed + 6))[..., None]
    pit = hsh(U, V, s=seed + 7) > 0.95
    conc = np.where(pit[..., None], conc * 0.72, conc)
    base = V < BR_BASE
    T = np.where(base[..., None], conc * 0.92, T)
    T = np.where(((V >= BR_BASE - 1) & (V < BR_BASE))[..., None], T * 0.7, T)   # shadow under the bricks
    beam = V >= BR_BEAM
    T = np.where(beam[..., None], conc * 1.06, T)
    T = np.where(((V >= BR_BEAM) & (V < BR_BEAM + 1))[..., None], T * 0.72, T)
    T = np.where((V >= TV - 1)[..., None], T * 1.12, T)
    # grout drips from the beam
    drip = (V >= BR_BEAM - 5) & (V < BR_BEAM) & (hsh(np.floor(U), s=seed + 8) > 0.86)
    drip &= (BR_BEAM - V) < 2 + 4 * hsh(np.floor(U), s=seed + 13)
    T = np.where(drip[..., None], mc * 0.98, T)
    return T


def tex_reboco(paint, seed):
    """Painted plaster (reboco) over the brick: faded, dirty paint flaking off
    in patches that show the grey render and, deeper, the bricks; a grey
    cement base band with splash dirt above it."""
    under = tex_tijolo(seed + 1)
    p = C(*paint)
    col = p * (0.9 + 0.14 * fbm2(UM, VM, 4, 4, seed))[..., None]
    col = col * (1.0 + 0.06 * np.clip((V - 40) / 40.0, 0, 1))[..., None]      # sun-faded higher up
    col = col * (0.96 + 0.06 * hsh(U, V, s=seed + 1))[..., None]
    # flaking: paint gone (grey render) and render gone (brick)
    fl = fbm2(UM, VM, 5, 4, seed + 2) + 0.18 * fbm2(UM, VM, 12, 2, seed + 3)
    render_c = C(150, 146, 136) * (0.88 + 0.18 * hsh(U, V, s=seed + 4))[..., None]
    t1 = (fl > 0.7) & (V > 6)
    t2 = (fl > 0.77) & (V > 6)
    T = np.where(t1[..., None], render_c, col)
    T = np.where(t2[..., None], under, T)
    rim = t1 & ~(np.roll(t1, 1, 0) & np.roll(t1, -1, 0) & np.roll(t1, 1, 1) & np.roll(t1, -1, 1))
    T = np.where(rim[..., None], col * 1.12, T)                 # chipped paint edge
    below = t1 & ~np.roll(t1, -2, 1)
    T = np.where((below & ~t2)[..., None], T * 0.8, T)
    # small spots and hairline cracks in the paint
    spot = (fbm2(UM, VM, 16, 2, seed + 5) > 0.74) & ~t1
    T = np.where(spot[..., None], T * 0.86, T)
    # cement base band (barra) and splash dirt above it
    conc = C(128, 124, 116) * (0.86 + 0.2 * fbm2(UM, VM, 6, 3, seed + 6))[..., None]
    conc = conc * (0.9 + 0.16 * hsh(U, V, s=seed + 7))[..., None]
    base = V < 10
    T = np.where(base[..., None], conc, T)
    T = np.where(((V >= 10) & (V < 11))[..., None], T * 0.74, T)
    splash = np.clip(1 - (V - 10) / 14.0, 0, 1) * (V >= 11) * (0.5 + 0.5 * fbm2(UM, VM, 10, 2, seed + 8))
    T = T * (1 - 0.32 * splash)[..., None] * C(1.0, 0.97, 0.93)
    return T


def tex_trem(seed):
    """Metro car side: white painted metal panels with a wide blue band and a
    thin yellow band under the windows, a dark skirt over the bogies and a
    light grey roof edge."""
    col = C(212, 214, 210) * (0.95 + 0.06 * fbm2(UM, VM, 3, 3, seed))[..., None]
    col = col * (0.98 + 0.03 * hsh(U, V, s=seed + 1))[..., None]
    seam = (U % 16) < 0.5
    col = np.where(seam[..., None], col * 0.86, col)
    blue = (V >= 12) & (V < 25)
    col = np.where(blue[..., None], C(40, 82, 168) * (0.95 + 0.06 * hsh(U, V, s=seed + 2))[..., None], col)
    yel = (V >= 25) & (V < 28)
    col = np.where(yel[..., None], C(236, 186, 40), col)
    col = np.where((V == 24.5)[..., None], col * 0.85, col)
    skirt = V < 9
    sk = C(54, 56, 60) * (0.9 + 0.14 * hsh(U // 2, V // 2, s=seed + 3))[..., None]
    box = skirt & (V < 7) & (((U + 4) % 16) < 7)
    sk = np.where(box[..., None], C(72, 74, 78), sk)
    col = np.where(skirt[..., None], sk, col)
    col = np.where(((V >= 9) & (V < 10))[..., None], C(30, 30, 32), col)       # rubbing strip
    roof = V >= 74
    col = np.where(roof[..., None], C(188, 190, 188) * np.where(V >= 78, 0.86, 1.0)[..., None], col)
    col = np.where(((V >= 73) & (V < 74))[..., None], col * 0.8, col)
    # grime from the rails and rain
    g = smooth(fbm2(UM, VM, 6, 3, seed + 4) - V / 50.0, 0.1, 0.4)
    col = mixc(col, C(96, 90, 80), 0.5 * g)
    return col


BR_MATERIALS = {
    # name: (facade fn, cap, trim, sill, curtain/blind style, exterior)
    "tijolo_baiano": (lambda s: tex_tijolo(s), (150, 146, 138), (176, 178, 170), (140, 136, 128), ("curtain", (150, 60, 50)), True),
    "reboco_amarelo": (lambda s: tex_reboco((206, 162, 60), s), (150, 146, 138), (52, 76, 116), (140, 136, 128), ("curtain", (120, 150, 190)), True),
    "reboco_azul": (lambda s: tex_reboco((70, 110, 168), s), (150, 146, 138), (214, 206, 180), (140, 136, 128), ("curtain", (200, 160, 70)), True),
    "reboco_rosa": (lambda s: tex_reboco((204, 128, 140), s), (150, 146, 138), (232, 230, 222), (140, 136, 128), ("curtain", (90, 140, 120)), True),
    "reboco_verde_agua": (lambda s: tex_reboco((112, 178, 160), s), (150, 146, 138), (132, 84, 56), (140, 136, 128), ("curtain", (200, 110, 120)), True),
    "trem": (lambda s: tex_trem(s), (196, 198, 196), (40, 42, 46), (40, 42, 46), ("plastic", (0, 0, 0)), True),
}
BR_MAT_ORDER = list(BR_MATERIALS)
MATERIALS.update(BR_MATERIALS)


def tex_vitro(trim, seed, open_=False):
    """Steel-framed favela window (vitrô): dark panes in a 2 x 3 grid with
    sky reflections; `open_` = the left column of panes swung inside."""
    u0, u1, v0, v1 = 6, 26, 30, 64
    t = np.clip((V - v0) / (v1 - v0), 0, 1)
    col = mixc(C(26, 32, 40), C(84, 104, 120), 0.6 * t ** 1.4)
    d = (U - u0) + (V - v0) * 0.8
    band = ((d % 19) < 2) | (((d + 6) % 19) < 1)
    col = np.where(band[..., None], mixc(col, C(170, 188, 196), 0.55 * np.ones(V.shape)), col)
    if open_:
        hole = U < 16
        col = np.where(hole[..., None], C(14, 14, 16) * (1 + 0.6 * t)[..., None], col)
    tc = C(*trim)
    mun = ((U >= 15.5) & (U < 16.5)) | ((U >= u0) & (U < u0 + 0.5)) | ((U >= u1 - 0.5) & (U < u1))
    for vb in (v0 + (v1 - v0) / 3.0, v0 + 2 * (v1 - v0) / 3.0):
        mun = mun | ((V >= vb - 0.5) & (V < vb + 0.5) & ~((U < 16) & open_))
    col = np.where(mun[..., None], tc * 0.92, col)
    if open_:   # the swung pane seen edge-on: a light frame line inside the hole
        edge = (U >= 10) & (U < 11) & (V >= v0 + 2) & (V < v1 - 2)
        col = np.where(edge[..., None], tc * 0.8, col)
    return col


def add_window_vitro(m, mat, state, seed):
    """Metal window in the standard opening (x 2..14, z 14..33): thin steel
    frame, small concrete sill, no wooden trim (the favela look)."""
    _, cap, trim, sill, curt, ext = MATERIALS[mat]
    m.cutbox(2, -1, 14, 14, 1, 33)
    for (x0, x1, z0, z1) in ((2, 3, 14, 33), (13, 14, 14, 33), (2, 14, 14, 15), (2, 14, 32, 33)):
        m.box(x0, -1, z0, x1, 0, z1, trim, n=0.04, mat=M_TRIM)
    m.box(2, -1, 13, 14, 2, 14, sill, n=0.08, mat=M_TRIM)
    m.box(3, -1, 15, 13, 0, 32, (0, 0, 0), n=0, mat=M_GLASS)
    if state == "broken":
        sill_top = (m.Z > 13) & (m.Z < 14) & (m.Y > -1) & (m.Y < 2) & (m.X > 2) & (m.X < 14)
        bits = sill_top & (m.rng.random(m.shape) > 0.72)
        m.put(bits, (150, 168, 166), n=0.1, mat=M_TRIM)


def add_window_trem(m, state, seed):
    """Big train window with a black rubber frame (x 1..15, z 16..35)."""
    m.cutbox(1, -1, 16, 15, 1, 35)
    for (x0, x1, z0, z1) in ((1, 2, 16, 35), (14, 15, 16, 35), (1, 15, 16, 17), (1, 15, 34, 35)):
        m.box(x0, -1, z0, x1, 1, z1, (34, 36, 40), n=0.03, mat=M_TRIM)
    m.box(2, -1, 17, 14, 0, 34, (0, 0, 0), n=0, mat=M_GLASS)
    if state == "open":   # top hopper tilted in
        m.box(2, 0, 30, 14, 1, 31, (60, 62, 66), n=0, mat=M_TRIM)


def tex_glass_trem(seed, open_=False):
    u0, u1, v0, v1 = 4, 28, 34, 68
    t = np.clip((V - v0) / (v1 - v0), 0, 1)
    col = mixc(C(22, 28, 36), C(70, 90, 108), 0.55 * t ** 1.3)
    d = (U - u0) + (V - v0) * 0.7
    band = ((d % 21) < 3) | (((d + 7) % 21) < 1)
    col = np.where(band[..., None], mixc(col, C(160, 178, 188), 0.5 * np.ones(V.shape)), col)
    if open_:
        col = np.where((V >= 60)[..., None], C(12, 12, 14), col)
    return col


def broken_keep_trem(seed):
    return broken_keep(seed, 4, 28, 34, 68)


def add_door_trem(m, T, seed):
    """Sliding double door of a metro car, both leaves pushed into the
    pockets: an opening with rubber seals, a yellow-edged step and the
    leaf edges (with their tall windows) visible at both sides."""
    m.cutbox(3, -1, 1, 13, 1, 36)
    m.box(3, -1, 0, 13, 2, 1, (70, 72, 74), n=0.04, mat=M_TRIM)          # step
    m.box(3, 1, 0, 13, 2, 1, (226, 180, 40), n=0.02, mat=M_TRIM)          # yellow nosing
    for x0 in (2, 13):
        m.box(x0, -1, 1, x0 + 1, 1, 36, (34, 36, 40), n=0.02, mat=M_TRIM)   # seals
    m.box(2, -1, 36, 14, 1, 37, (34, 36, 40), n=0.02, mat=M_TRIM)
    T = T.copy()
    for ua, ub in ((0, 4), (28, 32)):
        leaf = (U >= ua) & (U < ub) & (V >= 2) & (V < 72)
        T = np.where(leaf[..., None], C(190, 192, 190) * (0.96 + 0.05 * hsh(U, V, s=seed))[..., None], T)
        win = (U >= ua + 0.5) & (U < ub - 0.5) & (V >= 34) & (V < 66)
        T = np.where(win[..., None], C(30, 36, 44), T)
    return T


def br_wall_piece(mat, piece, orient, seed):
    """(Model, tex dict) of a v0.9 wall piece; same contract as wall_piece."""
    fn, cap, trim, sill, (style, cc), ext = BR_MATERIALS[mat]
    order = 30 + BR_MAT_ORDER.index(mat)
    mseed = order * 1000 + 77
    T = weather(fn(mseed), mseed + 50, ext=True, moss=(mat != "trem"), streaks=True)
    rng = np.random.default_rng(seed)
    m = base_wall(mat, seed)
    G, keep = None, None
    if piece.startswith("window"):
        state = {"window": "closed", "window_open": "open", "window_broken": "broken"}[piece]
        if mat == "trem":
            add_window_trem(m, state, seed)
            G = tex_glass_trem(mseed + 5, open_=(state == "open"))
            keep = broken_keep_trem(seed + 3) if state == "broken" else None
        else:
            add_window_vitro(m, mat, state, seed)
            T = sill_streaks(T, 5, 8, 26, rng)
            T = sill_streaks(T, 24, 27, 26, rng)
            G = tex_vitro(trim, mseed + 5, open_=(state == "open"))
            keep = broken_keep(seed + 3) if state == "broken" else None
            if state == "broken":
                T = bullet_holes(T, rng, 3)
    elif piece == "door_frame":
        if mat == "trem":
            T = add_door_trem(m, T, seed)
        else:
            add_door_frame(m, mat)
            T = T.copy()
            hg = (V > 20) & (V < 50) & ((U < 4) | (U > 27)) & (fbm2(UM, VM, 8, 2, seed) > 0.5)
            T = np.where(hg[..., None], T * 0.86, T)
    tex = {M_BODY: facade_sampler(T, orient)}
    if G is not None:
        tex[M_GLASS] = glass_sampler(G, orient, keep)
    if orient == "w":
        m = transpose_xy(m)
    return m, tex


def tex_trem_frente(seed, part=None):
    """Cab front of the metro car: the side livery wrapped round, a big
    windscreen, a destination display and two headlights. `part` None is a
    complete 1 m front; "a"/"b" are the start/end halves of a 2 m front."""
    col = tex_trem(seed)
    lo, hi = (3, 29) if part is None else ((5, 33) if part == "a" else (-1, 27))
    v0, v1 = 34, 68
    ws = (U >= lo) & (U < hi) & (V >= v0) & (V < v1)
    t = np.clip((V - v0) / (v1 - v0), 0, 1)
    glass = mixc(C(20, 26, 34), C(74, 96, 116), 0.6 * t ** 1.2)
    d = (U - lo) + (V - v0) * 0.7
    band = ((d % 23) < 3) | (((d + 8) % 23) < 1)
    glass = np.where(band[..., None], mixc(glass, C(170, 186, 196), 0.5 * np.ones(V.shape)), glass)
    col = np.where(ws[..., None], glass, col)
    ring = ((U >= lo - 1) & (U < hi + 1) & (V >= v0 - 1) & (V < v1 + 1)) & ~ws
    col = np.where(ring[..., None], C(30, 32, 36), col)
    if part is None:
        pil = (U >= 15.5) & (U < 16.5) & ws
        col = np.where(pil[..., None], C(30, 32, 36), col)
    # destination display over the windscreen
    dl, dh = (8, 24) if part is None else ((12, 32) if part == "a" else (0, 20))
    disp = (U >= dl) & (U < dh) & (V >= 70) & (V < 73)
    col = np.where(disp[..., None], C(24, 22, 20), col)
    dots = disp & ((U * 2) % 2 == 0) & (hsh(U, s=seed + 9) > 0.3) & ((V * 2) % 2 == 1)
    col = np.where(dots[..., None], C(250, 170, 40), col)
    # headlights in the blue band, a red tail light beside each
    for uc in ((6, 26) if part is None else ((7,) if part == "a" else (25,))):
        r = np.sqrt((U - uc) ** 2 + (V - 18.5) ** 2)
        col = np.where((r < 3.0)[..., None], C(40, 40, 44), col)
        col = np.where((r < 2.2)[..., None], C(255, 246, 214), col)
        side = uc - 4.5 if uc < 16 else uc + 4.5
        rt = (np.abs(U - side) < 1.0) & (np.abs(V - 18.5) < 1.0)
        col = np.where(rt[..., None], C(220, 40, 36), col)
    return col


def trem_frente(orient, seed, part=None):
    m = base_wall("trem", seed)
    T = tex_trem_frente(32077 if part is None else 32078, part)
    tex = {M_BODY: facade_sampler(T, orient)}
    if orient == "w":
        m = transpose_xy(m)
    return render(m, tex=tex, outline="top", sky_t=3)


# ---- iron bar fence and gate (grade de ferro) ------------------------------------
IRON = (142, 148, 156)        # light steel grey bars, as drawn in B_walls_clothes


def _iron_col(X, Y, Z):
    n = ihash(np.floor(X * 2), np.floor(Z * 2), seed=5)
    return np.array(IRON)[None, :] * (0.85 + 0.3 * n)[:, None]


def grade_leaf(m, state, x0=2, x1=15, z0=1, z1=27):
    """Gate leaf of flat bar frame and round bars, hinged at x0 on the post;
    closed along x, open swung into +y."""
    L = x1 - x0
    def bx(a0, a1, za, zb, col, **kw):
        if state == "closed":
            m.box(x0 + a0, 0, za, x0 + a1, 1, zb, col, **kw)
        else:
            m.box(x0, 1 + a0, za, x0 + 1, 1 + a1, zb, col, **kw)
    for za in (z0, z1 - 1, z0 + 7):
        bx(0, L, za, za + 1, IRON, n=0.08, mat=M_MISC)
    bx(0, 1, z0, z1, IRON, n=0.08, mat=M_MISC)
    bx(L - 1, L, z0, z1, IRON, n=0.08, mat=M_MISC)
    for a in range(2, L - 1, 2):
        bx(a, a + 1, z0, z1, _iron_col, n=0.05, mat=M_MISC)
    bx(L - 3, L - 1, 13, 15, (40, 40, 42), n=0, mat=M_MISC)     # latch box


def fence_grade(orient, seed, gate=None):
    """Iron bar fence (1.7 m) on a grey concrete post, as in the reference
    sheet's barred gate; `gate` closed/open makes the gate version."""
    m = Model(0, -1, 0, 16, 16, 32, seed)
    m.box(0, -1, 0, 2, 1, 29, (150, 146, 138), n=0.08, mat=M_MISC)      # post
    m.box(0, -1, 29, 2, 1, 30, (132, 128, 120), n=0.05, mat=M_MISC)
    if gate is None:
        m.box(2, -1, 0, 16, 1, 2, (138, 134, 126), n=0.08, mat=M_MISC)  # low kerb
        for za in (3, 26, 10):
            m.box(2, 0, za, 16, 1, za + 1, IRON, n=0.08, mat=M_MISC)
        for bx in range(3, 16, 2):
            m.box(bx, 0, 2, bx + 1, 1, 28, _iron_col, n=0.05, mat=M_MISC)
            m.box(bx, 0, 28, bx + 1, 1, 29, (70, 74, 78), n=0, mat=M_MISC)   # spear tip
    else:
        grade_leaf(m, gate)
    m.stain((104, 64, 40), 0.6, 0.35, 0.62, 0.8, mats=[M_MISC], seed=7)
    m.stain((70, 84, 46), 0.5, 0.3, 0.62, 0.8, zmax=4)
    if orient == "w":
        m = transpose_xy(m)
    return render(m, outline="full", sky_t=4)


# ---- corner pillar with rebar stubs and window bars ------------------------------
def pilar(orient, end, seed):
    """Grey concrete corner column of a favela house rising above the wall
    top with rusty rebar ends sticking out (waiting for the next floor).
    end 0 = at the edge's start corner, 1 = at its end corner (more room:
    the column rises higher there)."""
    cx = 0 if end == 0 else 16
    top = WALL_H + (1 if end == 0 else 7)      # the frame has 6 voxels of headroom at
    bar = top + (3 if end == 0 else 6)         # the start corner, 14 at the end corner
    m = Model(cx - 3, -3, 0, cx + 3, 3, bar + 1, seed)
    m.box(cx - 1.5, -1.5, 0, cx + 1.5, 1.5, top, (150, 146, 138), n=0.08, mat=M_MISC)
    m.stain((96, 94, 88), 0.5, 0.35, 0.58, 0.8, seed=3)
    m.stain((70, 84, 46), 0.6, 0.3, 0.6, 0.8, zmax=6)
    rng = np.random.default_rng(seed)
    for dx, dy in ((-0.9, -0.9), (0.9, -0.9), (-0.9, 0.9), (0.9, 0.9)):
        lean = rng.uniform(-0.6, 0.6, 2)
        m.seg((cx + dx, dy, top - 0.5), (cx + dx + lean[0], dy + lean[1], bar - rng.uniform(0, 1.5)), 0.45,
              (112, 62, 38), n=0.15, mat=M_MISC)
    m.box(cx - 1.5, -1.5, top - 1, cx + 1.5, 1.5, top, (162, 158, 150), n=0.05, mat=M_MISC)
    if orient == "w":
        m = transpose_xy(m)
    return render(m, outline="top", sky_t=3)


def grade_janela(orient, seed):
    """Iron bars in front of the standard window opening (overlay frame
    drawn after the window, like the barricade planks)."""
    m = Model(0, -1, 0, 16, 3, WALL_H + 1, seed)
    for za in (14, 23, 32):
        m.box(2, 1, za, 14, 2, za + 1, IRON, n=0.06, mat=M_MISC)
    for bx in range(3, 14, 2):
        m.box(bx, 1, 13, bx + 1, 2, 34, _iron_col, n=0.04, mat=M_MISC)
    m.stain((104, 64, 40), 0.5, 0.35, 0.62, 0.8, seed=5)
    if orient == "w":
        m = transpose_xy(m)
    return render(m, outline=None, sky_t=3)


# ---- pichação (graffiti) overlays ---------------------------------------------------
INK = {"black": (22, 22, 24), "red": (176, 28, 30), "white": (230, 228, 220), "blue": (36, 84, 186),
       "yellow": (246, 200, 40), "orange": (240, 124, 30), "green": (36, 150, 70), "purple": (104, 46, 150),
       "pink": (226, 70, 146), "cyan": (40, 170, 200), "navy": (20, 30, 80)}
US = U * F                      # facade samples, u to the right
VD = (NV - 1) - V * F           # facade samples, v DOWN from the wall top


class Paint:
    """Binary-alpha paint layer over the long face of a wall (samples)."""

    def __init__(self, seed):
        self.A = np.zeros((NU, NV), bool)
        self.col = np.zeros((NU, NV, 3))
        self.rng = np.random.default_rng(seed)
        self.seed = seed

    def fill(self, mask, colour, var=0.08):
        c = C(*INK.get(colour, colour)) if isinstance(colour, str) else C(*colour)
        c = c * (1 - var + 2 * var * hsh(U, V, s=self.seed + 1))[..., None]
        self.col = np.where(mask[..., None], c, self.col)
        self.A |= mask

    def spray(self, d, r, colour, over=1.6, dots=0.3, drips=0, s=0, edge=None, ew=1.0):
        """Stroke where the distance field d < r, an overspray of dots out
        to r + over and `drips` paint runs from the stroke's lower edge.
        `edge` paints a contrasting outline ew samples wide first, so the
        words read on any wall colour."""
        core = d < r
        if edge is not None:
            self.fill(d < r + ew, edge, var=0.04)
            r = r + ew
        halo = (d >= r) & (d < r + over) & (hsh(U, V, s=self.seed + 7 + s) < dots * (1 - (d - r) / over))
        mask = core | halo
        if drips:
            cols = np.nonzero(core.any(1))[0]
            if len(cols):
                for k in range(drips):
                    iu = int(self.rng.choice(cols))
                    ivs = np.nonzero(core[iu])[0]
                    lowest = int(ivs.min())                 # lowest v sample (v up) of the stroke
                    L = int(self.rng.integers(4, 18))
                    mask[iu, max(0, lowest - L):lowest] = True
        self.fill(mask, colour)
        return core


def text_field(text, cx, top, height, width=None, slant=0.0, jitter=0.0, seed=0, gap=_txt.GAP):
    """Distance field (samples) of `text` centred on u = cx with its cap line
    at VD = top, `height` samples tall (and at most `width` wide)."""
    segs, w = _txt.layout(text, gap)
    sy = height / 6.0
    sx = sy
    if width is not None and w * sx > width:
        sx = width / w
    ox = cx - w * sx / 2.0 - slant * 3 * sy
    rng = np.random.default_rng(seed)
    jit = None
    if jitter:
        table = rng.normal(0, jitter, (64, 2))
        jit = lambda x, y: tuple(table[int(abs(x * 7 + y * 3)) % 64])
    t = _txt.transform(segs, sx, sy, ox, top, slant=slant, jitter=jit)
    return _txt.field(t, US, VD)


def _cloud(cx, cy, rx, ry, seed, rough=0.25):
    n = fbm2(UM, VM, 6, 3, seed)
    d = np.sqrt(((US - cx) / rx) ** 2 + ((VD - cy) / ry) ** 2)
    return d + (n - 0.5) * rough * 2 < 1.0


def pixo(p, text, cx, top, height, width, colour="black", seed=0):
    """Tall angular pixação tag: narrow letters, thin strokes, a little slant."""
    d = text_field(text, cx, top, height, width, slant=0.12, jitter=0.35, seed=seed, gap=0.9)
    p.spray(d, 0.85, colour, over=0.8, dots=0.25, drips=1, s=seed)


def bubble(p, text, cx, top, height, width, fill, fill2, outline, shine=(255, 255, 255), seed=0):
    """Bubble-letter piece: fat rounded strokes, a two-tone fill, a dark
    outline and a few white shine marks."""
    d = text_field(text, cx, top, height, width, slant=0.05, jitter=0.25, seed=seed, gap=1.6)
    r = max(1.4, height / 20.0)
    p.fill(d < r + 1.1, outline, var=0.03)
    inner = d < r
    grad = np.clip((VD - top) / max(height, 1), 0, 1)
    c1, c2 = C(*INK.get(fill, fill)), C(*INK.get(fill2, fill2))
    p.col = np.where(inner[..., None], mixc(c1, c2, smooth(grad, 0.45, 0.9)), p.col)
    p.A |= inner
    sh = inner & (d < r * 0.45) & (hsh(np.floor(US / 3), np.floor(VD / 3), s=seed + 3) > 0.8)
    p.fill(sh, shine, var=0.0)


PICHACAO = [
    "FAVELA (bubble piece: yellow/orange letters, dark outline, purple-blue cloud, colour splashes)",
    "SOS (red with a white edge, drips) + black pixo tags CRIA and ZN",
    "NÃO ENTRE / INFECTADOS (white with a red edge)",
    "TEM GENTE AQUI (black)",
    "ÁGUA → (blue with a white edge)",
    "FORA ZUMBI (red with a black edge) + black pixo tag LOKO",
    "A QUARENTENA MENTIU (black with a white edge)",
    "SANTA AURORA RESISTE (green with a yellow edge and navy shadow)",
    "PAZ (bubble piece: white/cyan letters, navy outline, pink-orange cloud)",
    "X search mark (orange, black edge): 4/3 top, SA left, Z right, 2 bottom",
    "pixo tags only: CRIAS / ZN04 (black)",
    "pixo tags only: LOKOS / SA (black) + a small red heart",
]


def pichacao_paint(idx, seed):
    """Paint layer of graffiti frame `idx` (see PICHACAO) for an n wall."""
    p = Paint(seed)
    rng = p.rng
    if idx == 0:
        cl = _cloud(32, 64, 33, 24, seed + 1, 0.3)
        p.fill(cl, "purple", 0.1)
        p.fill(_cloud(32, 64, 29, 18, seed + 2, 0.35) & cl, "blue", 0.1)
        for k, c in enumerate(("orange", "green", "pink", "cyan", "red")):
            sp = _cloud(rng.uniform(6, 58), rng.uniform(40, 92), rng.uniform(4, 8), rng.uniform(3, 6), seed + 10 + k, 0.5)
            p.fill(sp, c, 0.1)
        bubble(p, "FAVELA", 32, 49, 30, 61, "yellow", "orange", "navy", seed=seed + 3)
    elif idx == 1:
        d = text_field("SOS", 32, 48, 34, 58, slant=0.04, jitter=0.6, seed=seed)
        p.spray(d, 2.4, "red", over=2.0, dots=0.35, drips=6, s=1, edge="white", ew=1.0)
        pixo(p, "CRIA", 18, 24, 14, 26, seed=seed + 2)
        pixo(p, "ZN", 50, 92, 12, 14, seed=seed + 4)
    elif idx == 2:
        for k, (t, top) in enumerate((("NÃO", 34), ("ENTRE", 52), ("INFEC-", 70), ("TADOS", 88))):
            d = text_field(t, 32 + rng.uniform(-2, 2), top, 13, 58, slant=0.06, jitter=0.45, seed=seed + k)
            p.spray(d, 1.3, "white", over=1.0, dots=0.3, drips=2, s=k, edge="red", ew=0.9)
    elif idx == 3:
        for k, (t, top) in enumerate((("TEM", 40), ("GENTE", 60), ("AQUI", 80))):
            d = text_field(t, 32 + rng.uniform(-2, 2), top, 15, 58, slant=0.05, jitter=0.45, seed=seed + k)
            p.spray(d, 1.5, "black", over=1.2, dots=0.3, drips=1, s=k)
    elif idx == 4:
        d = text_field("ÁGUA", 32, 44, 18, 56, slant=0.04, jitter=0.4, seed=seed)
        p.spray(d, 1.7, "blue", over=1.4, dots=0.3, drips=3, s=1, edge="white", ew=1.0)
        d = text_field("→", 32, 72, 22, 50, jitter=0.3, seed=seed + 1)
        p.spray(d, 2.2, "blue", over=1.4, dots=0.3, drips=2, s=2, edge="white", ew=1.0)
    elif idx == 5:
        for k, (t, top) in enumerate((("FORA", 44), ("ZUMBI", 68))):
            d = text_field(t, 32, top, 18, 60, slant=0.08, jitter=0.5, seed=seed + k)
            p.spray(d, 1.8, "red", over=1.5, dots=0.35, drips=3, s=k, edge="black", ew=1.0)
        pixo(p, "LOKO", 32, 96, 14, 34, seed=seed + 5)
    elif idx == 6:
        for k, (t, top) in enumerate((("A", 26), ("QUAREN-", 44), ("TENA", 62), ("MENTIU", 80))):
            d = text_field(t, 32 + rng.uniform(-1.5, 1.5), top, 13, 60, slant=0.05, jitter=0.4, seed=seed + k)
            p.spray(d, 1.4, "black", over=1.1, dots=0.3, drips=1, s=k, edge="white", ew=0.8)
    elif idx == 7:
        for k, (t, top) in enumerate((("SANTA", 36), ("AURORA", 56), ("RESISTE", 76))):
            d = text_field(t, 32, top, 14, 61, slant=0.04, jitter=0.35, seed=seed + k)
            sh = text_field(t, 33.2, top + 1.6, 14, 61, slant=0.04, jitter=0.35, seed=seed + k)
            p.spray(sh, 1.5, "navy", over=0.8, dots=0.2, s=10 + k)
            p.spray(d, 1.5, "green", over=1.0, dots=0.25, drips=1, s=k, edge="yellow", ew=0.8)
    elif idx == 8:
        cl = _cloud(32, 62, 28, 21, seed + 1, 0.3)
        p.fill(cl, "pink", 0.1)
        p.fill(_cloud(30, 64, 21, 15, seed + 2, 0.35) & cl, "orange", 0.1)
        bubble(p, "PAZ", 32, 48, 28, 56, "white", "cyan", "navy", seed=seed + 3)
    elif idx == 9:
        d = text_field("X", 32, 30, 60, 54, jitter=0.5, seed=seed)
        p.spray(d, 2.6, "orange", over=1.5, dots=0.35, drips=4, s=1, edge="black", ew=1.0)
        for t, cx, top, h in (("4/3", 32, 20, 12), ("SA", 12, 56, 12), ("Z", 52, 56, 12), ("2", 32, 98, 12)):
            d = text_field(t, cx, top, h, 24, jitter=0.25, seed=seed + 3)
            p.spray(d, 1.2, "orange", over=0.8, dots=0.25, s=3, edge="black", ew=0.8)
    elif idx == 10:
        pixo(p, "CRIAS", 32, 30, 26, 58, seed=seed + 1)
        pixo(p, "ZN04", 34, 72, 22, 44, seed=seed + 2)
    elif idx == 11:
        pixo(p, "LOKOS", 31, 40, 28, 58, seed=seed + 1)
        pixo(p, "SA", 18, 84, 18, 20, seed=seed + 2)
        hx, hy = 48, 92
        heart = (np.abs(US - hx) + (VD - hy) * 0.9 < 5) & (VD > hy - 5) | \
            (np.hypot(US - hx + 2.4, VD - hy + 3) < 2.6) | (np.hypot(US - hx - 2.4, VD - hy + 3) < 2.6)
        p.fill(heart, "red", 0.05)
    return p


def pichacao(orient, idx, seed):
    """Graffiti overlay frame: painted on the long face of a wall only (same
    geometry and anchor as crack_* / blood_wall_*). Mirrored in u on w walls
    so that the text reads left to right on screen."""
    p = pichacao_paint(idx, seed)
    A, col = p.A, p.col
    if orient == "w":
        A, col = A[::-1], col[::-1]
    m = base_wall("plaster_white", seed)
    long_face = 1 if orient == "n" else 2

    def fn(P):
        ut, vt = _uv(P, orient)
        keep = A[ut, vt] & (P["f"] == long_face)
        return col[ut, vt], keep
    if orient == "w":
        m = transpose_xy(m)
    return render(m, tex={M_BODY: fn}, outline=None, inner=0, ao=0, sky_t=0, hilite=1.0)


def build_walls_br():
    """All v0.9 frames, in a fixed order after the older ones."""
    frames = []
    seed = 3000
    for mat in BR_MAT_ORDER:
        for o in ("n", "w"):
            for piece in ("plain", "window", "window_open", "window_broken", "door_frame"):
                seed += 1
                m, tex = br_wall_piece(mat, piece, o, seed)
                spr = render(m, tex=tex, outline="top", sky_t=3)
                frames.append(("%s_%s_%s" % (mat, o, piece), frame_of(spr)))
    for o in ("n", "w"):
        frames.append(("trem_frente_%s" % o, frame_of(trem_frente(o, 3100))))
        for part in ("a", "b"):
            frames.append(("trem_frente_%s_%s" % (o, part), frame_of(trem_frente(o, 3101, part))))
    for o in ("n", "w"):
        frames.append(("grade_ferro_%s" % o, frame_of(fence_grade(o, 3200))))
        frames.append(("grade_ferro_%s_gate_closed" % o, frame_of(fence_grade(o, 3200, gate="closed"))))
        frames.append(("grade_ferro_%s_gate_open" % o, frame_of(fence_grade(o, 3200, gate="open"))))
    for o in ("n", "w"):
        for i in range(len(PICHACAO)):
            frames.append(("pichacao_%s_%d" % (o, i), frame_of(pichacao(o, i, 3300 + i))))
    for o in ("n", "w"):
        for end in (0, 1):
            frames.append(("pilar_%s_%d" % (o, end), frame_of(pilar(o, end, 3400 + end))))
        frames.append(("grade_janela_%s" % o, frame_of(grade_janela(o, 3410))))
    return frames
