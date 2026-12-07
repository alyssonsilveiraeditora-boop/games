"""Floor and roof diamonds (64 x 32) for DEAD CITY.

Every pixel of the diamond is mapped back to world tile coordinates
(x, y) in [0, 1) with the inverse of the contract projection, so planks,
tiles, lane lines and furrows follow the world axes. Low-frequency noise is
periodic over one tile (seamless with itself); variant-specific noise is
blended in only away from the tile edges, so `_0/_1/..` variants also tile
with each other.
"""
import numpy as np

from env_kit import fbm2, ihash, smooth, vnoise2, vnoise2a, finish

TW, TH = 64, 32
PX = 1.0 / 32   # tile-units width of a 1px axis-aligned iso line


def _grid():
    py, px = np.mgrid[0:TH, 0:TW]
    sx = px + 0.5 - 32
    sy = py + 0.5
    x = (sx / 32 + sy / 16) / 2
    y = (sy / 16 - sx / 32) / 2
    mask = (x >= 0) & (x < 1) & (y >= 0) & (y < 1)
    return px[mask], py[mask], x[mask], y[mask], mask


_PX, _PY, _X, _Y, MASK = _grid()


def C(*rgb):
    return np.array(rgb, np.float64)


def mix(a, b, t):
    t = np.asarray(t, np.float64)
    if t.ndim == 1:
        t = t[:, None]
    return a * (1 - t) + b * t


class Tile:
    def __init__(self, seed, var=0):
        self.px, self.py, self.x, self.y = _PX, _PY, _X, _Y
        self.seed, self.var = seed, var
        self.N = len(self.x)
        self.ed = np.minimum(np.minimum(self.x, 1 - self.x), np.minimum(self.y, 1 - self.y))
        self.sx = self.px + 0.5
        self.sy = self.py + 0.5

    def n(self, freq, octv=3, s=0, shared=False):
        a = fbm2(self.x, self.y, freq, octv, self.seed * 31 + s)
        if shared:
            return a
        b = fbm2(self.x, self.y, freq, octv, self.seed * 31 + s + 7777 * (self.var + 1))
        w = smooth(self.ed, 0.03, 0.24)
        return a * (1 - w) + b * w

    def h(self, s=0, dx=0, dy=0):
        return ihash(self.px + dx, self.py + dy, seed=self.seed * 97 + s + 1013 * self.var)

    def fill(self, col):
        return np.broadcast_to(np.asarray(col, np.float64), (self.N, 3)).copy()

    def interior(self, m=0.12):
        return self.ed > m

    # ---- line rasterising (Chebyshev distance in screen space => 1px lines)
    def lines(self, segs, width=1.0):
        out = np.zeros(self.N, bool)
        for (x0, y0), (x1, y1) in segs:
            a = np.array([32 * (x0 - y0) + 32, 16 * (x0 + y0)])
            b = np.array([32 * (x1 - y1) + 32, 16 * (x1 + y1)])
            d = b - a
            L2 = max(d @ d, 1e-9)
            t = np.clip(((self.sx - a[0]) * d[0] + (self.sy - a[1]) * d[1]) / L2, 0, 1)
            qx = self.sx - (a[0] + t * d[0])
            qy = self.sy - (a[1] + t * d[1])
            out |= np.maximum(np.abs(qx), np.abs(qy)) < 0.5 * width
        return out

    def crack(self, rng, start, ang, length, branches=2, lo=0.1, hi=0.9, step=0.05):
        segs = []

        def walk(p, a, L, depth):
            while L > 0:
                a += rng.normal(0, 0.45)
                q = (p[0] + np.cos(a) * step, p[1] + np.sin(a) * step)
                if not (lo < q[0] < hi and lo < q[1] < hi):
                    break
                segs.append((p, q))
                if depth < branches and rng.random() < 0.18:
                    walk(q, a + rng.choice([-1, 1]) * rng.uniform(0.6, 1.2), L * 0.45, depth + 1)
                p = q
                L -= step
        walk(start, ang, length, 0)
        return segs

    def blobs(self, rng, count, rmin, rmax, lo=0.15, hi=0.85, s=0):
        """Irregular blotches (stains/puddles) kept off the tile edges."""
        w = np.zeros(self.N)
        for i in range(count):
            cx, cy = rng.uniform(lo, hi, 2)
            r = rng.uniform(rmin, rmax)
            d = np.sqrt((self.x - cx) ** 2 + ((self.y - cy)) ** 2)
            jitter = (fbm2(self.x, self.y, 8, 2, self.seed + 55 * i + s) - 0.5) * r * 0.9
            w = np.maximum(w, smooth(r - d + jitter, 0.0, r * 0.35))
        return w


# --------------------------------------------------------------------------
# natural ground
# --------------------------------------------------------------------------
def grass(t, dry=False):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    if dry:
        dark, mid, light, alt = C(78, 72, 46), C(110, 100, 64), C(140, 128, 86), C(92, 92, 58)
    else:
        dark, mid, light, alt = C(40, 54, 30), C(62, 78, 40), C(92, 102, 54), C(102, 96, 56)
    n1 = t.n(3, 3, 1)
    n2 = t.n(5, 2, 2)
    col = mix(dark, mid, smooth(n1, 0.25, 0.75))
    col = mix(col, alt, 0.45 * smooth(n2, 0.6, 0.85))
    # blades: bright tip pixel with a dark root pixel under it
    tip = t.h(1) > 0.8
    root = t.h(1, 0, -1) > 0.8
    tip2 = t.h(2) > 0.9
    col = np.where(tip[:, None], mix(col, light, 0.75), col)
    col = np.where(tip2[:, None], mix(col, light * 1.05, 0.9), col)
    col = np.where(root[:, None] & ~tip[:, None], col * 0.72, col)
    col *= (0.94 + 0.12 * t.h(3))[:, None]
    if t.var == 1:   # clover / darker weed clumps
        w = t.blobs(rng, 3, 0.06, 0.12)
        col = mix(col, col * 0.78 + C(0, 6, 0), w * (t.h(4) > 0.35))
    if t.var == 2 and not dry:   # a few tiny faded flowers
        fl = (t.h(5) > 0.985) & t.interior(0.1)
        fc = np.where((t.h(6) > 0.5)[:, None], C(178, 170, 132), C(150, 140, 160))
        col = np.where(fl[:, None], fc, col)
    if t.var == 3:   # trampled bare patch
        w = t.blobs(rng, 1, 0.12, 0.18)
        dirt = C(92, 76, 54) * (0.9 + 0.2 * t.h(7))[:, None]
        col = mix(col, dirt, w * smooth(t.n(9, 2, 8), 0.3, 0.6))
    return col


def dirt(t):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    base, dk, lt = C(92, 74, 54), C(66, 52, 38), C(124, 104, 80)
    n1 = t.n(4, 3, 1)
    col = mix(dk, base, smooth(n1, 0.2, 0.7))
    col = mix(col, lt, 0.4 * smooth(t.n(7, 2, 2), 0.6, 0.85))
    peb = t.h(1) > 0.93
    sh = t.h(1, -1, -1) > 0.93
    col = np.where(peb[:, None], C(138, 128, 112) * (0.85 + 0.3 * t.h(2))[:, None], col)
    col = np.where(sh[:, None] & ~peb[:, None], col * 0.7, col)
    col *= (0.93 + 0.14 * t.h(3))[:, None]
    if t.var == 1:
        segs = t.crack(rng, (0.35, 0.4), 0.3, 0.55, 1)
        col = np.where(t.lines(segs)[:, None], col * 0.55, col)
    return col


def mud(t):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = mix(C(46, 36, 28), C(74, 58, 42), smooth(t.n(4, 3, 1), 0.2, 0.75))
    wet = smooth(t.n(3, 2, 2), 0.55, 0.75)
    col = mix(col, C(78, 80, 78), wet * 0.45)
    w = t.blobs(rng, 1, 0.12, 0.2)
    pud = mix(C(46, 50, 50), C(80, 86, 86), smooth(t.n(12, 1, 3), 0.4, 0.9) * 0.5)
    col = mix(col, pud, w)
    rim = (w > 0.05) & (w < 0.5)
    col = np.where(rim[:, None], col * 0.82, col)
    col *= (0.93 + 0.14 * t.h(3))[:, None]
    return col


def sand(t):
    rip = 0.5 + 0.5 * np.sin(2 * np.pi * (6 * t.x + 2 * t.y + 0.25 * t.n(2, 2, 4, shared=True)))
    col = mix(C(136, 120, 88), C(166, 150, 112), smooth(t.n(3, 3, 1), 0.2, 0.8))
    col = col * (0.92 + 0.1 * smooth(rip, 0.3, 0.9))[:, None]
    col *= (0.95 + 0.1 * t.h(1))[:, None]
    grit = t.h(2) > 0.95
    return np.where(grit[:, None], col * 0.78, col)


def forest_floor(t):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = mix(C(44, 36, 26), C(70, 56, 40), smooth(t.n(4, 3, 1), 0.2, 0.8))
    moss = smooth(t.n(3, 2, 2), 0.58, 0.78)
    col = mix(col, C(58, 72, 38) * (0.9 + 0.2 * t.h(9))[:, None], moss * 0.85)
    # leaf litter: 2x1 pixel flecks in autumn tones
    cell = ihash(t.px // 2, t.py, seed=t.seed + 5 + t.var)
    pick = ihash(t.px // 2, t.py, seed=t.seed + 6 + t.var)
    leaves = np.array([[110, 72, 38], [128, 96, 52], [90, 84, 44], [82, 52, 34], [140, 112, 66]], float)
    lc = leaves[(pick * 5).astype(int) % 5]
    lf = (cell > 0.72) & (moss < 0.5)
    col = np.where(lf[:, None], lc * (0.85 + 0.25 * t.h(4))[:, None], col)
    # twigs
    segs = []
    for i in range(3 + t.var):
        p = rng.uniform(0.15, 0.85, 2)
        a = rng.uniform(0, np.pi)
        L = rng.uniform(0.08, 0.16)
        segs.append(((p[0], p[1]), (p[0] + np.cos(a) * L, p[1] + np.sin(a) * L)))
    col = np.where(t.lines(segs)[:, None], C(60, 44, 30), col)
    col *= (0.92 + 0.14 * t.h(3))[:, None]
    return col


def soil(t, wet=False, tilled=False):
    if wet:
        col = mix(C(36, 28, 22), C(58, 44, 34), smooth(t.n(4, 3, 1), 0.2, 0.8))
        col = mix(col, C(70, 70, 70), 0.25 * smooth(t.n(6, 2, 2), 0.6, 0.85))
    else:
        col = mix(C(58, 44, 32), C(88, 68, 48), smooth(t.n(4, 3, 1), 0.2, 0.8))
    if tilled:
        ph = (t.y * 4) % 1.0   # furrows run along world x
        ridge = np.cos(2 * np.pi * ph)
        col = col * (0.78 + 0.3 * smooth(ridge, -0.6, 0.9))[:, None]
        clod = (t.h(1) > 0.9) & (ridge > 0.2)
        col = np.where(clod[:, None], col * 1.18, col)
    col *= (0.92 + 0.15 * t.h(3))[:, None]
    return col


# --------------------------------------------------------------------------
# urban
# --------------------------------------------------------------------------
def asphalt(t, tone=1.0):
    col = mix(C(46, 46, 48), C(66, 65, 64), smooth(t.n(4, 3, 1), 0.2, 0.8)) * tone
    col = mix(col, C(74, 72, 68) * tone, 0.35 * smooth(t.n(8, 2, 2), 0.6, 0.85))
    agg = t.h(1)
    col = np.where((agg > 0.9)[:, None], col * 1.28, col)
    col = np.where((agg < 0.06)[:, None], col * 0.72, col)
    col *= (0.95 + 0.1 * t.h(2))[:, None]
    return col


def asphalt_var(t):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = asphalt(t)
    if t.var == 1:   # oil stain
        w = t.blobs(rng, 1, 0.12, 0.2)
        col = mix(col, col * 0.62, w * 0.8)
    if t.var == 2:   # repair patch aligned with the world axes + hairline crack
        x0, y0 = rng.uniform(0.2, 0.35, 2)
        x1, y1 = x0 + rng.uniform(0.3, 0.42), y0 + rng.uniform(0.25, 0.4)
        inside = (t.x > x0) & (t.x < x1) & (t.y > y0) & (t.y < y1)
        col = np.where(inside[:, None], col * 0.8, col)
        edge = t.lines([((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))])
        col = np.where(edge[:, None], col * 0.62, col)
    return col


def asphalt_line(t, axis):
    col = asphalt(t)
    c = t.y if axis == "x" else t.x
    line = np.abs(c - 0.5) < 0.055
    wear = smooth(t.n(10, 2, 7, shared=True), 0.5, 0.75) + 0.3 * (t.h(5) > 0.8)
    paint = C(160, 136, 66) * (0.92 + 0.12 * t.h(6))[:, None]
    return np.where((line & (wear < 0.6))[:, None], paint, col)


def asphalt_crack(t):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = asphalt(t)
    segs = t.crack(rng, (0.2 + 0.1 * t.var, 0.3), 0.6, 0.9, 3)
    segs += t.crack(rng, (0.7, 0.25 + 0.2 * t.var), 2.2, 0.6, 2)
    m = t.lines(segs)
    edge = t.lines(segs, 3.0) & ~m
    col = np.where(edge[:, None], col * 0.86, col)
    col = np.where(m[:, None], C(22, 22, 22), col)
    if t.var == 1:   # weed growing out of the crack
        cx, cy = segs[len(segs) // 2][0]
        sx, sy = 32 * (cx - cy) + 32, 16 * (cx + cy)
        d = np.abs(t.sx - sx) + np.abs(t.sy - sy) * 2
        wd = (d < 3.5) & (t.h(9) > 0.25)
        col = np.where(wd[:, None], C(70, 86, 42) * (0.8 + 0.4 * t.h(8))[:, None], col)
    return col


def concrete(t, base=(124, 121, 114), joints=True, var_crack=True):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    b = C(*base)
    col = mix(b * 0.86, b * 1.06, smooth(t.n(3, 4, 1), 0.2, 0.8))
    col = mix(col, b * 0.8, 0.5 * smooth(t.n(6, 2, 2), 0.62, 0.82))
    col *= (0.95 + 0.1 * t.h(1))[:, None]
    col = np.where((t.h(2) > 0.97)[:, None], col * 0.82, col)
    if joints:
        j = (t.x < PX) | (t.y < PX)
        col = np.where(j[:, None], b * 0.6, col)
    if t.var == 1 and var_crack:
        segs = t.crack(rng, (0.3, 0.6), -0.4, 0.7, 1)
        col = np.where(t.lines(segs)[:, None], b * 0.45, col)
    return col


def sidewalk(t):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = concrete(t, (134, 130, 122), joints=True, var_crack=False)
    # scored middle line (along y) and dirt in the joints
    sc = ((t.x - 0.5) % 1.0) < PX
    col = np.where(sc[:, None], col * 0.8, col)
    gum = (t.h(11) > 0.993) & t.interior(0.06)
    col = np.where(gum[:, None], C(70, 68, 66), col)
    if t.var == 1:
        segs = t.crack(rng, (0.55, 0.2), 1.9, 0.6, 2)
        col = np.where(t.lines(segs)[:, None], C(60, 58, 56), col)
        wj = ((t.x < 2 * PX) | (t.y < 2 * PX)) & (t.y > 0.3) & (t.y < 0.55) & (t.h(12) > 0.4)
        col = np.where(wj[:, None], C(66, 84, 40), col)
    w = t.blobs(rng, 1, 0.08, 0.16)
    col = mix(col, col * 0.84, w * 0.6)
    return col


def parking(t, line=False):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = asphalt(t, 1.08)
    w = t.blobs(rng, 1, 0.1, 0.16, 0.35, 0.65)
    col = mix(col, col * 0.66, w * 0.75)
    if line:
        ln = np.abs(t.x - 0.5) < 0.05
        wear = smooth(t.n(10, 2, 7, shared=True), 0.5, 0.75) + 0.3 * (t.h(5) > 0.82)
        col = np.where((ln & (wear < 0.6))[:, None], C(170, 168, 156) * (0.9 + 0.12 * t.h(6))[:, None], col)
    return col


def gravel(t):
    """Periodic jittered Voronoi pebbles; edge cells share colours across variants."""
    G = 9
    best = np.full(t.N, 9.0)
    second = np.full(t.N, 9.0)
    bid = np.zeros(t.N, np.int64)
    gx = np.floor(t.x * G).astype(int)
    gy = np.floor(t.y * G).astype(int)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            cx, cy = gx + dx, gy + dy
            wx, wy = np.mod(cx, G), np.mod(cy, G)
            jx = ihash(wx, wy, seed=t.seed + 1)
            jy = ihash(wx, wy, seed=t.seed + 2)
            px_ = (cx + 0.15 + 0.7 * jx) / G
            py_ = (cy + 0.15 + 0.7 * jy) / G
            ddx = (t.x - px_) * 2.0
            ddy = (t.y - py_) * 2.0
            d = np.sqrt(ddx * ddx + ddy * ddy + 0.6 * ddx * ddy)
            sec = d < best
            second = np.where(sec, best, np.minimum(second, d))
            bid = np.where(sec, wx * G + wy, bid)
            best = np.where(sec, d, best)
    edge = np.isin(bid // G, (0, G - 1)) | np.isin(bid % G, (0, G - 1))
    tone = np.where(edge, ihash(bid, seed=t.seed + 3), ihash(bid, seed=t.seed + 3 + 50 * t.var))
    pal = np.array([[118, 114, 106], [98, 92, 84], [134, 126, 112], [86, 82, 78], [120, 104, 86]], float)
    col = pal[(tone * 5).astype(int) % 5] * (0.88 + 0.2 * ihash(bid, seed=t.seed + 4))[:, None]
    gap = (second - best) < 0.018
    col = np.where(gap[:, None], col * 0.5, col)
    col *= (0.94 + 0.1 * t.h(1))[:, None]
    return col


# --------------------------------------------------------------------------
# interiors
# --------------------------------------------------------------------------
def wood_floor(t, along="x", boards=8, base=(108, 78, 52), rough=False):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    u, v = (t.x, t.y) if along == "x" else (t.y, t.x)
    b = np.floor(v * boards).astype(int)
    fv = (v * boards) % 1.0
    j1 = 0.1 + 0.35 * ihash(b, seed=t.seed + 1)
    j2 = j1 + 0.3 + 0.25 * ihash(b, seed=t.seed + 2)
    inner = (u >= j1) & (u < j2)
    tone = np.where(inner, ihash(b, 1, seed=t.seed + 3), ihash(b, 2, seed=t.seed + 3))
    bc = C(*base) * (0.8 + 0.34 * tone)[:, None]
    grain = vnoise2a(u, v, 3, boards * 4, t.seed + 4) if along == "x" else vnoise2a(v, u, boards * 4, 3, t.seed + 4)
    col = bc * (0.88 + 0.2 * grain)[:, None]
    col *= (0.96 + 0.08 * t.h(1))[:, None]
    gap = fv < boards / 32.0 * (2 if rough else 1)   # exactly 1 (2) px rows
    col = np.where(gap[:, None], col * 0.42, col)
    joint = (((u - j1) % 1.0) < PX) | (((u - j2) % 1.0) < PX)
    col = np.where((joint & ~gap)[:, None], col * 0.5, col)
    nail = ((np.abs(u - j1 - 0.03) < 0.012) | (np.abs(u - j2 - 0.03) < 0.012)) & (np.abs(fv - 0.55) < 0.12)
    col = np.where((nail & ~gap)[:, None], C(52, 48, 46), col)
    if rough:
        knot = t.h(7) > 0.985
        col = np.where(knot[:, None], col * 0.62, col)
    if t.var == 1:   # water damage stain
        w = t.blobs(rng, 1, 0.14, 0.2)
        col = mix(col, col * 0.7 + C(4, 2, 0), w * 0.8)
    if t.var == 2:   # scratches and grime
        segs = []
        for i in range(4):
            p = rng.uniform(0.2, 0.8, 2)
            a = rng.uniform(0, np.pi)
            segs.append(((p[0], p[1]), (p[0] + np.cos(a) * 0.14, p[1] + np.sin(a) * 0.14)))
        col = np.where(t.lines(segs)[:, None], col * 1.18, col)
        col = mix(col, col * 0.82, 0.6 * smooth(t.n(5, 2, 9), 0.55, 0.8))
    return col


def tiles(t, n, ca, cb, grout, pattern="checker", wear=0.12, gw=0.06):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    ix = np.floor(t.x * n).astype(int)
    iy = np.floor(t.y * n).astype(int)
    if pattern == "checker":
        sel = (ix + iy) % 2 == 0
    elif pattern == "random":
        sel = ihash(ix % n, iy % n, seed=t.seed + 1) > 0.18
    else:
        sel = np.ones(t.N, bool)
    col = np.where(sel[:, None], C(*ca), C(*cb))
    col = col * (0.94 + 0.08 * ihash(ix % n, iy % n, seed=t.seed + 2))[:, None]
    col *= (0.96 + 0.08 * t.h(1))[:, None]
    fx = (t.x * n) % 1.0
    fy = (t.y * n) % 1.0
    g = (fx < n * PX) | (fy < n * PX)
    col = np.where(g[:, None], C(*grout) * (0.9 + 0.2 * t.h(2))[:, None], col)
    col = mix(col, col * 0.8, wear * smooth(t.n(4, 3, 3), 0.5, 0.85) * 4)
    chip = (t.h(4) > 0.992) & ~g
    col = np.where(chip[:, None], col * 0.7, col)
    if t.var == 0:
        segs = t.crack(rng, (0.6, 0.55), 2.5, 0.25, 0)
        col = np.where(t.lines(segs)[:, None], col * 0.6, col)
    return col


def carpet(t, base):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    b = C(*base)
    col = mix(b * 0.86, b * 1.06, smooth(t.n(5, 3, 1), 0.15, 0.85))
    fib = t.h(1)
    col *= (0.9 + 0.18 * fib)[:, None]
    col = np.where((t.h(2) > 0.94)[:, None], col * 0.8, col)
    w = t.blobs(rng, 1, 0.08, 0.15)
    col = mix(col, col * 0.62 + C(6, 4, 0), w * 0.7)
    tr = smooth(t.n(3, 2, 5), 0.6, 0.85)
    col = mix(col, col * 0.85 + C(14, 12, 8), tr * 0.5)
    return col


def linoleum(t):
    rng = np.random.default_rng(t.seed * 10 + t.var)
    ix = np.floor(t.x * 2).astype(int)
    iy = np.floor(t.y * 2).astype(int)
    a = (ix + iy) % 2 == 0
    col = np.where(a[:, None], C(150, 144, 124), C(138, 136, 120))
    fl = t.h(1)
    col = np.where((fl > 0.9)[:, None], col * 0.82, col)
    col = np.where((fl < 0.05)[:, None], col * 1.1, col)
    seam = ((t.x * 2) % 1.0 < 2 * PX) | ((t.y * 2) % 1.0 < 2 * PX)
    col = np.where(seam[:, None], col * 0.84, col)
    segs = []
    for i in range(2):
        p = rng.uniform(0.2, 0.75, 2)
        a2 = rng.uniform(0, np.pi)
        segs.append(((p[0], p[1]), (p[0] + np.cos(a2) * 0.12, p[1] + np.sin(a2) * 0.12)))
    col = np.where(t.lines(segs)[:, None], col * 0.7, col)
    col = mix(col, col * 0.82, 0.5 * smooth(t.n(4, 3, 2), 0.55, 0.85))
    return col


def water(t):
    col = mix(C(30, 44, 46), C(48, 64, 64), smooth(t.n(3, 3, 1), 0.2, 0.8))
    w = (t.x + t.y) * 6 + 0.6 * t.n(2, 2, 2) + t.var * 0.33
    rip = np.sin(2 * np.pi * w)
    col = np.where((rip > 0.82)[:, None] & (t.h(1) > 0.35)[:, None], C(78, 98, 96), col)
    col = np.where((rip < -0.85)[:, None], col * 0.82, col)
    sp = t.h(2) > 0.992
    col = np.where(sp[:, None], C(150, 170, 164), col)
    scum = smooth(t.n(4, 2, 3), 0.7, 0.85)
    return mix(col, C(66, 72, 48), scum * 0.6)


# --------------------------------------------------------------------------
# roofs
# --------------------------------------------------------------------------
def shingles(t, base):
    b = C(*base)
    rows = 6
    r = np.floor(t.y * rows).astype(int)
    fy = (t.y * rows) % 1.0
    tabs = 3
    off = (r % 2) * 0.5 / tabs
    tx = np.floor(((t.x + off) % 1.0) * tabs).astype(int)
    tone = ihash(r % rows, tx % tabs, seed=t.seed + 1)
    col = b * (0.82 + 0.3 * tone)[:, None]
    col = col * (0.88 + 0.18 * fy)[:, None]          # lighter towards the lower lip
    col = np.where((fy > 1 - rows * PX)[:, None], col * 0.55, col)   # 1px shadow under each row
    slot = (((t.x + off) * tabs) % 1.0) < tabs * PX
    col = np.where(slot[:, None], col * 0.6, col)
    gran = t.h(1)
    col *= (0.9 + 0.18 * gran)[:, None]
    lichen = smooth(t.n(4, 2, 3), 0.66, 0.82)
    col = mix(col, C(92, 100, 70), lichen * 0.6 * (t.h(4) > 0.4))
    miss = ihash(r % rows, tx % tabs, seed=t.seed + 9 + t.var) > 0.95
    col = np.where(miss[:, None], C(52, 44, 36), col)
    return col


def roof_metal(t):
    ph = (t.x * 8) % 1.0
    col = C(98, 104, 106) * (0.8 + 0.3 * smooth(np.sin(2 * np.pi * ph), -0.8, 0.8))[:, None]
    seam = ph < 8 * PX
    col = np.where(seam[:, None], col * 1.2, col)
    rust = smooth(t.n(4, 3, 1), 0.58, 0.78)
    streak = vnoise2a(t.x, t.y, 16, 2, t.seed + 5)
    col = mix(col, C(104, 70, 48) * (0.8 + 0.3 * t.h(2))[:, None], rust * (0.45 + 0.35 * streak))
    col *= (0.95 + 0.1 * t.h(1))[:, None]
    return col


def roof_tar(t):
    col = mix(C(34, 34, 36), C(52, 50, 50), smooth(t.n(4, 3, 1), 0.2, 0.8))
    gr = t.h(1) > 0.85
    col = np.where(gr[:, None], C(96, 92, 86) * (0.8 + 0.3 * t.h(2))[:, None], col)
    seam = ((t.y - 0.5) % 1.0) < 2 * PX
    col = np.where(seam[:, None], col * 0.7, col)
    pud = smooth(t.n(3, 2, 4), 0.68, 0.8)
    return mix(col, C(58, 66, 68), pud * 0.7)


# --------------------------------------------------------------------------
# registries
# --------------------------------------------------------------------------
FLOORS = []


def _f(name, seed, fn, var=0):
    FLOORS.append((name, seed, fn, var))


for i in range(4):
    _f("grass_%d" % i, 11, lambda t: grass(t), i)
for i in range(2):
    _f("grass_dry_%d" % i, 12, lambda t: grass(t, True), i)
for i in range(2):
    _f("dirt_%d" % i, 13, dirt, i)
_f("mud_0", 14, mud)
_f("sand_0", 15, sand)
for i in range(2):
    _f("forest_floor_%d" % i, 16, forest_floor, i)
_f("soil_tilled_0", 17, lambda t: soil(t, tilled=True))
_f("soil_wet_0", 18, lambda t: soil(t, wet=True))
for i in range(3):
    _f("asphalt_%d" % i, 19, asphalt_var, i)
_f("asphalt_line_x", 19, lambda t: asphalt_line(t, "x"), 5)
_f("asphalt_line_y", 19, lambda t: asphalt_line(t, "y"), 6)
for i in range(2):
    _f("asphalt_crack_%d" % i, 19, asphalt_crack, i + 3)
for i in range(2):
    _f("sidewalk_%d" % i, 20, sidewalk, i)
_f("parking_0", 21, parking)
_f("parking_line_0", 21, lambda t: parking(t, True), 1)
for i in range(2):
    _f("gravel_%d" % i, 22, gravel, i)
for i in range(2):
    _f("concrete_%d" % i, 23, lambda t: concrete(t), i)
for i in range(3):
    _f("wood_floor_%d" % i, 24, lambda t: wood_floor(t), i)
_f("tile_kitchen_0", 25, lambda t: tiles(t, 4, (172, 166, 146), (66, 68, 70), (110, 106, 96)))
_f("tile_bathroom_0", 26, lambda t: tiles(t, 8, (176, 178, 172), (118, 140, 146), (128, 130, 124), "random", 0.1, 0.07))
_f("carpet_red_0", 27, lambda t: carpet(t, (98, 48, 44)))
_f("carpet_blue_0", 28, lambda t: carpet(t, (56, 66, 88)))
_f("carpet_brown_0", 29, lambda t: carpet(t, (98, 76, 56)))
_f("linoleum_0", 30, linoleum)
_f("tile_hospital_0", 31, lambda t: tiles(t, 2, (148, 160, 150), (140, 152, 144), (106, 114, 108), "flat", 0.1, 0.035))
_f("tile_store_0", 32, lambda t: tiles(t, 2, (170, 168, 158), (120, 120, 116), (124, 122, 116), "checker", 0.14, 0.035))
for i in range(3):
    _f("water_%d" % i, 33, water, i)
_f("floor_plank_0", 34, lambda t: wood_floor(t, "y", 4, (112, 100, 84), rough=True))

ROOFS = [
    ("roof_shingle_red", 40, lambda t: shingles(t, (112, 54, 44))),
    ("roof_shingle_gray", 41, lambda t: shingles(t, (84, 86, 88))),
    ("roof_shingle_brown", 42, lambda t: shingles(t, (92, 70, 52))),
    ("roof_flat_concrete", 43, lambda t: concrete(t, (118, 116, 110))),
    ("roof_metal", 44, roof_metal),
    ("roof_tar", 45, roof_tar),
]


def render_tile(seed, fn, var=0, rim=False):
    t = Tile(seed, var)
    col = fn(t)
    if rim:
        # slightly darker 2px rim so a roof reads as one panelled surface
        sxe = np.minimum.reduce([t.x * 32, (1 - t.x) * 32, t.y * 32, (1 - t.y) * 32])
        col = np.where((sxe < 1.0)[:, None], col * 0.84, col)
        col = np.where(((sxe >= 1.0) & (sxe < 2.0))[:, None], col * 0.92, col)
    lum = (col @ np.array([0.3, 0.55, 0.15]))[:, None]
    col = lum + (col - lum) * 0.82   # keep the ground desaturated
    img = np.zeros((TH, TW, 3))
    img[MASK] = col
    return finish(img, MASK)


def build_floors():
    return [(n, render_tile(s, f, v)) for n, s, f, v in FLOORS]


def build_roofs():
    return [(n, render_tile(s, f, 0, rim=True)) for n, s, f in ROOFS]
