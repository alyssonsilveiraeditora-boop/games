"""Floor and roof diamonds (64 x 32 logical px) for DEAD CITY, drawn as HD art.

Every sample of the frame is mapped back to world tile coordinates (x, y)
with the inverse of the contract projection, so planks, tiles, lane lines
and furrows follow the world axes. Low-frequency noise is periodic over one
tile (seamless with itself); variant-specific noise is blended in only away
from the tile edges, so `_0/_1/..` variants also tile with each other.

HD (v0.6): a frame holds HD texels per logical pixel and a GUT-pixel margin
of the same pattern around the diamond, so smooth (mipmapped) sampling at
the diamond's edges reads the tile's own continuation, never a neighbour
frame or transparency. Each texel averages SS x SS samples (anti-aliased
lines and joints). Per-texel noise (Tile.h) works on HD texels, so grain,
grit and grass are twice as fine as the 1x art. Floors are opaque frames
that the game clips to the diamond; roofs keep the diamond (plus a one-texel
overlap) in alpha because they are drawn as rectangles.
"""
import numpy as np

from env_kit import HD, fbm2, ihash, smooth, vnoise2, vnoise2a

SS = 2                            # samples per HD texel side (averaged)
GUT = 4                           # logical px of pattern around the diamond
TW, TH = 64, 32                   # the diamond, logical px
FW, FH = TW + 2 * GUT, TH + 2 * GUT   # one atlas frame, logical px
PX = 1.0 / 32   # tile-units width of a 1px (logical) axis-aligned iso line


def _grid():
    D = HD * SS
    gy, gx = np.mgrid[0:FH * D, 0:FW * D]
    sx = (gx + 0.5) / D - GUT         # logical px; 0 = left of the diamond's box
    sy = (gy + 0.5) / D - GUT         # logical px; 0 = the diamond's top vertex
    x = ((sx - 32) / 32 + sy / 16) / 2
    y = (sy / 16 - (sx - 32) / 32) / 2
    mask = (x >= 0) & (x < 1) & (y >= 0) & (y < 1)
    hx = np.floor(sx * HD).astype(np.int64)
    hy = np.floor(sy * HD).astype(np.int64)
    return hx.ravel(), hy.ravel(), x.ravel(), y.ravel(), mask, sx.ravel(), sy.ravel()


_PX, _PY, _X, _Y, MASK, _SX, _SY = _grid()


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
        self.sx = _SX   # logical screen px of each sample (box origin)
        self.sy = _SY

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

    # ---- line rasterising (Chebyshev distance in logical screen px => 1px lines)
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


def joint_lines(t, col, joint, dark=0.8):
    """Saw-cut joints on the tile's north (y=0) and/or west (x=0) edge.

    Paved families are drawn without per-tile joints; the generator places
    the `_jn/_jw/_jnw` tiles on a slab grid (every 2-4 tiles) so joints mark
    big slabs instead of a 1 m dashed grid."""
    if not joint:
        return col
    m = np.zeros(t.N, bool)
    lip = np.zeros(t.N, bool)
    if "n" in joint:
        m |= t.y < PX
        lip |= (t.y >= PX) & (t.y < 2 * PX)
    if "w" in joint:
        m |= t.x < PX
        lip |= (t.x >= PX) & (t.x < 2 * PX)
    col = np.where((lip & ~m)[:, None], col * 1.05, col)
    return np.where(m[:, None], col * dark, col)


def concrete(t, base=(121, 118, 111), joint="", crack=False, stains=0):
    """Poured concrete: soft mottling, aggregate specks, no tile grid."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    b = C(*base)
    # flat base: any low-frequency mottling repeats every tile and the
    # palette quantiser turns it into camouflage blotches
    col = t.fill(b)
    agg = t.h(2)
    col = np.where((agg > 0.97)[:, None], col * 0.9, col)
    col = np.where((agg < 0.02)[:, None], col * 1.07, col)
    for i in range(stains):
        w = t.blobs(rng, 1, 0.08, 0.14, s=i * 7)
        col = mix(col, col * 0.88, w * 0.6)
    if crack:
        segs = t.crack(rng, (0.3, 0.6), -0.4, 0.5, 1)
        col = np.where(t.lines(segs)[:, None], col * 0.7, col)
    return joint_lines(t, col, joint, 0.82)


def sidewalk(t, joint=""):
    """Light brushed concrete sidewalk; slab joints come from the joint tiles."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = concrete(t, (136, 132, 124), stains=1 if t.var == 1 else 0)
    gum = (t.h(11) > 0.997) & t.interior(0.08)
    col = np.where(gum[:, None], C(88, 86, 82), col)
    if t.var == 2:   # the rare cracked slab
        segs = t.crack(rng, (0.55, 0.25), 1.9, 0.4, 0)
        col = np.where(t.lines(segs)[:, None], col * 0.8, col)
    return joint_lines(t, col, joint, 0.8)


def concrete_stained(t, joint=""):
    """Industrial yard concrete: darker, oil stains and faint tyre tracks."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = concrete(t, (112, 110, 104), stains=1 if t.var == 1 else 0)
    if t.var == 2:   # the rare oil stain
        w = t.blobs(rng, 1, 0.12, 0.2)
        col = mix(col, col * 0.66 + C(2, 2, 4), w * 0.8)
    return joint_lines(t, col, joint, 0.78)


def _stone_tone(t, cid, shared, pal, s=0):
    """Palette colour for a stone/brick id; `shared` stones (those crossing
    the tile edge) use the family seed only so every variant agrees."""
    a = ihash(*cid, seed=t.seed + 40 + s)
    b = ihash(*cid, seed=t.seed + 40 + s + 131 * (t.var + 1))
    tone = np.where(shared, a, b)
    pal = np.asarray(pal, np.float64)
    k = (tone * len(pal)).astype(int) % len(pal)
    shade = 0.92 + 0.14 * np.where(shared, ihash(*cid, seed=t.seed + 77 + s), ihash(*cid, seed=t.seed + 78 + s + 31 * t.var))
    return pal[k] * shade[:, None]


def _bevel(col, fu, fv, gu, gv, lo=0.82, hi=1.08):
    """Light on the brick's near-top edge, shade on its far edge, gap at 0."""
    col = np.where(((fu < 2 * gu) | (fv < 2 * gv))[:, None], col * hi, col)
    col = np.where(((fu > 1 - gu) | (fv > 1 - gv))[:, None], col * lo, col)
    return col


def pavers(t, pal, gap_col, nx=2, ny=4, along="x"):
    """Rectangular interlocking pavers in running bond."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    u, v = (t.x, t.y) if along == "x" else (t.y, t.x)
    row = np.floor(v * ny).astype(int)
    off = (row % 2) * 0.5
    uu = u * nx + off
    cx = np.floor(uu).astype(int)
    fu, fv = uu - cx, v * ny - row
    cid = (np.mod(cx, nx), np.mod(row, ny))
    shared = (off > 0) & (cid[0] == 0)
    col = _stone_tone(t, cid, shared, pal)
    col *= (0.95 + 0.08 * t.n(6, 2, 3))[:, None]
    col *= (0.96 + 0.07 * t.h(1))[:, None]
    gu, gv = 0.9 * PX * nx, 0.9 * PX * ny
    col = _bevel(col, fu, fv, gu, gv)
    gap = (fu < gu) | (fv < gv)
    moss = smooth(t.n(5, 2, 6), 0.62, 0.8)
    gc = mix(C(*gap_col), C(58, 70, 40), moss * (t.var == 1))
    col = np.where(gap[:, None], gc * (0.9 + 0.2 * t.h(2))[:, None], col)
    w = t.blobs(rng, 1, 0.08, 0.14)
    col = mix(col, col * 0.84, w * 0.5)
    return col


def basket(t, pal, gap_col, nb=2):
    """Basket-weave brick paving: 2x2 blocks of paired bricks, alternating."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    bx = np.floor(t.x * nb).astype(int)
    by = np.floor(t.y * nb).astype(int)
    a = t.x * nb - bx
    b = t.y * nb - by
    horiz = (bx + by) % 2 == 0
    k = np.where(horiz, np.floor(b * 2), np.floor(a * 2)).astype(int)
    fu = np.where(horiz, a, (a * 2) % 1.0)
    fv = np.where(horiz, (b * 2) % 1.0, b)
    cid = (np.mod(bx, nb), np.mod(by, nb), k)
    col = _stone_tone(t, cid, np.zeros(t.N, bool), pal)
    col *= (0.96 + 0.07 * t.h(1))[:, None]
    gu = np.where(horiz, 0.9 * PX * nb, 1.8 * PX * nb)
    gv = np.where(horiz, 1.8 * PX * nb, 0.9 * PX * nb)
    col = _bevel(col, fu, fv, gu, gv)
    gap = (fu < gu) | (fv < gv)
    col = np.where(gap[:, None], C(*gap_col) * (0.9 + 0.2 * t.h(2))[:, None], col)
    w = t.blobs(rng, 1, 0.08, 0.15)
    return mix(col, col * 0.82, w * 0.45)


def cobble(t, pal, gap_col, nx=5, ny=6):
    """Granite setts (paralelepipedo): rows with staggered, rounded blocks."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    row = np.floor(t.y * ny).astype(int)
    off = ihash(np.mod(row, ny), seed=t.seed + 9)
    uu = t.x * nx + off
    cx = np.floor(uu).astype(int)
    fu, fv = uu - cx, t.y * ny - row
    cid = (np.mod(cx, nx), np.mod(row, ny))
    shared = cid[0] == 0
    col = _stone_tone(t, cid, shared, pal)
    grain = t.h(1)
    col = np.where((grain > 0.9)[:, None], col * 1.12, col)
    col = np.where((grain < 0.08)[:, None], col * 0.84, col)
    # rounded tops: darker towards each block's rim
    e = np.minimum(np.minimum(fu, 1 - fu) / nx, np.minimum(fv, 1 - fv) / ny)
    col *= (0.8 + 0.22 * smooth(e, 0.0, 0.03))[:, None]
    col = np.where(((fu < 0.25) & (fv < 0.35))[:, None], col * 1.06, col)
    gap = (fu < 1.2 * PX * nx) | (fv < 1.2 * PX * ny)
    gc = mix(C(*gap_col), C(52, 64, 36), smooth(t.n(5, 2, 6), 0.6, 0.78) * (t.var == 2))
    col = np.where(gap[:, None], gc * (0.85 + 0.25 * t.h(2))[:, None], col)
    w = t.blobs(rng, 1, 0.1, 0.16)
    return mix(col, col * 0.8, w * 0.35)


def _voronoi_lattice(t, nx, ny, stagger=0.5, jitter=0.0, aspect=1.0, s=0, var_inner=False):
    """Periodic Voronoi over a (staggered) lattice: (id_x, id_y, best, second)."""
    gx = np.floor(t.x * nx).astype(int)
    gy = np.floor(t.y * ny).astype(int)
    best = np.full(t.N, 9.0)
    second = np.full(t.N, 9.0)
    ix = np.zeros(t.N, np.int64)
    iy = np.zeros(t.N, np.int64)
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1, 2):
            j = gy + dj
            i = gx + di
            wj = np.mod(j, ny)
            wi = np.mod(i, nx)
            vs = 0
            if var_inner:   # points away from the tile edge move per variant
                vs = np.where((wi > 0) & (wi < nx - 1) & (wj > 0) & (wj < ny - 1), 100 * (t.var + 1), 0)
            jx = ihash(wi, wj, seed=t.seed + 1 + s) - 0.5
            jy = ihash(wi, wj, seed=t.seed + 2 + s) - 0.5
            if var_inner:
                jx = np.where(vs > 0, ihash(wi, wj, seed=t.seed + 101 + s + 100 * t.var) - 0.5, jx)
                jy = np.where(vs > 0, ihash(wi, wj, seed=t.seed + 102 + s + 100 * t.var) - 0.5, jy)
            px_ = (i + 0.25 + stagger * (np.mod(j, 2)) + jitter * jx) / nx
            py_ = (j + 0.5 + jitter * jy) / ny
            ddx = (t.x - px_) * nx
            ddy = (t.y - py_) * ny * aspect
            d = np.sqrt(ddx * ddx + ddy * ddy)
            sec = d < best
            second = np.where(sec, best, np.minimum(second, d))
            ix = np.where(sec, wi, ix)
            iy = np.where(sec, wj, iy)
            best = np.where(sec, d, best)
    return ix, iy, best, second


def hexpave(t, pal, gap_col, n=4):
    """Hexagonal concrete pavers (sextavado)."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    ix, iy, best, second = _voronoi_lattice(t, n, n, 0.5, 0.0, 0.866)
    edge = (ix == 0) | (ix == n - 1) | (iy == 0) | (iy == n - 1)
    col = _stone_tone(t, (ix, iy), edge, pal)
    col *= (0.96 + 0.08 * t.h(1))[:, None]
    col *= (0.86 + 0.16 * smooth(second - best, 0.0, 0.35))[:, None]
    gap = (second - best) < 0.1
    col = np.where(gap[:, None], C(*gap_col) * (0.9 + 0.2 * t.h(2))[:, None], col)
    w = t.blobs(rng, 1, 0.08, 0.15)
    return mix(col, col * 0.84, w * 0.4)


def mosaic(t, light, dark, pattern="wave", n=12):
    """Portuguese-style stone mosaic: small irregular setts, two colours."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    ix, iy, best, second = _voronoi_lattice(t, n, n, 0.5, 0.7, 1.0)
    cx = (ix + 0.5) / n
    cy = (iy + 0.5) / n
    if pattern == "wave":
        band = np.mod(cy + 0.16 * np.sin(2 * np.pi * cx), 0.5) / 0.5
        dk = band < 0.42
    else:   # checker squares (diamonds on screen)
        dk = (np.floor(cx * 2) + np.floor(cy * 2)) % 2 == 0
    tone = 0.88 + 0.2 * ihash(ix, iy, seed=t.seed + 5)
    col = np.where(dk[:, None], C(*dark), C(*light)) * tone[:, None]
    col *= (0.88 + 0.14 * smooth(second - best, 0.0, 0.4))[:, None]
    gap = (second - best) < 0.14
    col = np.where(gap[:, None], mix(C(*light), C(*dark), 0.55) * 0.82, col)
    col = mix(col, col * 0.78, 0.5 * smooth(t.n(4, 3, 3), 0.6, 0.85))
    if t.var == 2:   # a sunken patch where setts went missing
        w = t.blobs(rng, 1, 0.07, 0.11)
        col = mix(col, C(98, 86, 68) * (0.85 + 0.3 * t.h(4))[:, None], smooth(w, 0.4, 0.6))
    return col


def slabs(t, pal, gap_col, n=2):
    """Large granite slabs with speckled grain."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    ix = np.floor(t.x * n).astype(int)
    iy = np.floor(t.y * n).astype(int)
    col = _stone_tone(t, (np.mod(ix, n), np.mod(iy, n)), np.zeros(t.N, bool), pal)
    g = t.h(1)
    col = np.where((g > 0.86)[:, None], col * 1.14, col)
    col = np.where((g < 0.12)[:, None], col * 0.82, col)
    col = np.where((t.h(5) > 0.985)[:, None], C(150, 120, 112), col)
    fu = t.x * n - ix
    fv = t.y * n - iy
    col = _bevel(col, fu, fv, PX * n, PX * n, 0.86, 1.06)
    gap = (fu < PX * n) | (fv < PX * n)
    col = np.where(gap[:, None], C(*gap_col), col)
    if t.var == 2:
        segs = t.crack(rng, (0.2, 0.3), 0.7, 0.35, 0, 0.05, 0.45)
        col = np.where(t.lines(segs)[:, None], col * 0.7, col)
    return col


def terracotta(t, n=3):
    """Square terracotta patio tiles with pale grout."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    pal = [(140, 84, 60), (134, 80, 58), (146, 90, 64), (130, 78, 58)]
    ix = np.floor(t.x * n).astype(int)
    iy = np.floor(t.y * n).astype(int)
    col = _stone_tone(t, (np.mod(ix, n), np.mod(iy, n)), np.zeros(t.N, bool), pal)
    col *= (0.93 + 0.1 * t.n(5, 2, 2))[:, None]
    col = np.where((t.h(1) > 0.97)[:, None], col * 0.8, col)
    fu = t.x * n - ix
    fv = t.y * n - iy
    col = _bevel(col, fu, fv, PX * n, PX * n, 0.86, 1.06)
    gap = (fu < PX * n) | (fv < PX * n)
    col = np.where(gap[:, None], C(146, 140, 128) * (0.92 + 0.1 * t.h(2))[:, None], col)
    w = t.blobs(rng, 1, 0.08, 0.14)
    return mix(col, col * 0.86, w * 0.4)


def flagstone(t):
    """Irregular flat stones set in mortar (player-built stone floor)."""
    ix, iy, best, second = _voronoi_lattice(t, 4, 4, 0.5, 0.75, 1.0, s=3, var_inner=True)
    edge = (ix == 0) | (ix == 3) | (iy == 0) | (iy == 3)
    pal = [(118, 114, 104), (104, 98, 88), (126, 118, 100), (96, 94, 90), (112, 104, 86)]
    col = _stone_tone(t, (ix, iy), edge, pal)
    col *= (0.94 + 0.1 * t.n(6, 2, 2))[:, None]
    g = t.h(1)
    col = np.where((g > 0.92)[:, None], col * 1.1, col)
    col *= (0.9 + 0.12 * smooth(second - best, 0.0, 0.3))[:, None]
    gap = (second - best) < 0.1
    return np.where(gap[:, None], C(138, 132, 118) * (0.9 + 0.15 * t.h(2))[:, None], col)


def lawn(t):
    """Kept lawn: even green, fine blades, no tile-sized pattern."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    dark, mid, light = C(50, 70, 36), C(62, 84, 42), C(96, 116, 60)
    # only fine blade noise: tile-periodic mottling would show as a grid
    col = mix(dark, mid, 0.45 + 0.2 * t.h(5))
    tip = t.h(1) > 0.82
    root = t.h(1, 0, -1) > 0.82
    col = np.where(tip[:, None], mix(col, light, 0.6), col)
    col = np.where(root[:, None] & ~tip[:, None], col * 0.8, col)
    col *= (0.95 + 0.1 * t.h(3))[:, None]
    if t.var == 2:   # a yellowed dry patch
        w = t.blobs(rng, 1, 0.1, 0.16)
        col = mix(col, C(110, 104, 62) * (0.9 + 0.15 * t.h(4))[:, None], w * 0.6)
    return col


def clay(t):
    """Red earth (terra roxa): packed reddish soil with grit."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    base, dk, lt = C(118, 64, 42), C(86, 46, 32), C(146, 88, 60)
    col = mix(dk, base, smooth(t.n(4, 3, 1), 0.2, 0.75))
    col = mix(col, lt, 0.35 * smooth(t.n(7, 2, 2), 0.6, 0.85))
    peb = t.h(1) > 0.94
    col = np.where(peb[:, None], C(150, 130, 110) * (0.85 + 0.3 * t.h(2))[:, None], col)
    col = np.where((t.h(1, -1, -1) > 0.94)[:, None] & ~peb[:, None], col * 0.72, col)
    col *= (0.93 + 0.14 * t.h(3))[:, None]
    if t.var == 1:   # dried rut
        segs = t.crack(rng, (0.3, 0.45), 0.2, 0.5, 1)
        col = np.where(t.lines(segs)[:, None], col * 0.6, col)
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


def roof_planks(t):
    """Rough boards laid down the slope with tar-paper strips over the joints (v0.4)."""
    col = wood_floor(t, "x", 5, (104, 84, 62), rough=True)
    lap = ((t.x * 5) % 1.0) < 3 * PX
    col = np.where(lap[:, None], mix(col, C(46, 44, 42), 0.75), col)
    moss = smooth(t.n(4, 2, 5), 0.68, 0.84)
    return mix(col, C(82, 92, 60), moss * 0.5)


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
for i in range(3):
    _f("sidewalk_%d" % i, 20, sidewalk, i)
for j in ("n", "w", "nw"):
    _f("sidewalk_j" + j, 20, lambda t, j=j: sidewalk(t, j), 0)
_f("parking_0", 21, parking)
_f("parking_line_0", 21, lambda t: parking(t, True), 1)
for i in range(2):
    _f("gravel_%d" % i, 22, gravel, i)
for i in range(4):
    _f("concrete_%d" % i, 23, lambda t: concrete(t, stains=1 if t.var == 1 else 0, crack=t.var == 3), i)
for j in ("n", "w", "nw"):
    _f("concrete_j" + j, 23, lambda t, j=j: concrete(t, joint=j), 0)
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

# --- v0.4 ground variety: every district picks its own paving ------------
GRAY_PAVER = [(128, 126, 120), (118, 116, 112), (136, 132, 124), (110, 108, 104)]
RED_BRICK = [(128, 72, 54), (122, 68, 52), (134, 78, 58), (118, 66, 52), (126, 76, 60)]
GRANITE = [(116, 112, 106), (106, 104, 100), (124, 118, 110), (98, 96, 94), (118, 110, 100)]
SLAB_LIGHT = [(150, 146, 136), (140, 136, 128), (158, 152, 140), (132, 130, 124)]
SLAB_DARK = [(94, 92, 90), (86, 85, 84), (100, 98, 96), (80, 80, 80)]
HEX_GRAY = [(124, 122, 116), (116, 114, 110), (132, 128, 120)]
for i in range(3):
    _f("concrete_stained_%d" % i, 50, concrete_stained, i)
for j in ("n", "w", "nw"):
    _f("concrete_stained_j" + j, 50, lambda t, j=j: concrete_stained(t, j), 0)
for i in range(3):
    _f("pavers_gray_%d" % i, 51, lambda t: pavers(t, GRAY_PAVER, (78, 76, 70)), i)
for i in range(3):
    _f("pavers_red_%d" % i, 52, lambda t: pavers(t, RED_BRICK, (92, 84, 72), along="y"), i)
for i in range(3):
    _f("basket_brick_%d" % i, 53, lambda t: basket(t, RED_BRICK, (100, 92, 80)), i)
for i in range(3):
    _f("cobble_%d" % i, 54, lambda t: cobble(t, GRANITE, (70, 64, 56)), i)
for i in range(3):
    _f("mosaic_wave_%d" % i, 55, lambda t: mosaic(t, (168, 162, 148), (72, 70, 68), "wave"), i)
for i in range(3):
    _f("mosaic_diamond_%d" % i, 56, lambda t: mosaic(t, (164, 158, 144), (122, 72, 54), "diamond"), i)
for i in range(3):
    _f("slab_light_%d" % i, 57, lambda t: slabs(t, SLAB_LIGHT, (104, 100, 94)), i)
for i in range(3):
    _f("slab_dark_%d" % i, 58, lambda t: slabs(t, SLAB_DARK, (60, 60, 62)), i)
for i in range(3):
    _f("hex_pavers_%d" % i, 59, lambda t: hexpave(t, HEX_GRAY, (80, 78, 72)), i)
for i in range(3):
    _f("terracotta_%d" % i, 60, terracotta, i)
for i in range(3):
    _f("lawn_%d" % i, 61, lawn, i)
for i in range(2):
    _f("clay_%d" % i, 62, clay, i)
for i in range(3):
    _f("floor_stone_%d" % i, 63, flagstone, i)

ROOFS = [
    ("roof_shingle_red", 40, lambda t: shingles(t, (112, 54, 44))),
    ("roof_shingle_gray", 41, lambda t: shingles(t, (84, 86, 88))),
    ("roof_shingle_brown", 42, lambda t: shingles(t, (92, 70, 52))),
    ("roof_flat_concrete", 43, lambda t: concrete(t, (118, 116, 110))),
    ("roof_metal", 44, roof_metal),
    ("roof_tar", 45, roof_tar),
    # v0.4 player-built roofs (seeds after the originals keep their look unchanged)
    ("roof_planks", 46, lambda t: roof_planks(t)),
]


# --------------------------------------------------------------------------
# v0.9 Brazilian regions: calçadão, metro track and platform, favela floors
# and roofs. Registered after every older frame with seeds 70+ (floors) and
# 47+ (roofs), so the look and the index of every existing frame stay as
# they were.
# --------------------------------------------------------------------------
CAL_PERIOD = 4        # tiles: calçadão frames repeat every 4 x 4 tiles
CAL_STONES = 12       # Portuguese setts per tile side (~8 cm stones)
CAL_WAVE = 4.0        # tiles per wave along the promenade
CAL_BAND = 1.0        # tiles: width of one black or one white band
CAL_AMP = 0.62        # tiles: wave amplitude (crest to centre line)
CAL_SQUARE = 1.6      # >0 rounds the crests and steepens the flanks
CAL_LIGHT = (208, 192, 162)   # warm limestone (pedra portuguesa branca), cream as drawn
CAL_DARK = (44, 42, 44)       # basalt (pedra portuguesa preta)


def _world_voronoi(t, n, ox, oy, period, jitter=0.72, s=0):
    """Jittered Voronoi in WORLD coordinates (tile offset ox, oy), periodic
    over `period` tiles. Returns the wrapped cell id, the cell centre in
    world coordinates and the nearest/second distances (cell units)."""
    X = t.x + ox
    Y = t.y + oy
    N = n * period
    gx = np.floor(X * n).astype(np.int64)
    gy = np.floor(Y * n).astype(np.int64)
    best = np.full(t.N, 9.0)
    second = np.full(t.N, 9.0)
    cid = np.zeros(t.N, np.int64)
    cxw = np.zeros(t.N)
    cyw = np.zeros(t.N)
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1):
            i = gx + di
            j = gy + dj
            wi = np.mod(i, N)
            wj = np.mod(j, N)
            jx = ihash(wi, wj, seed=t.seed + 1 + s) - 0.5
            jy = ihash(wi, wj, seed=t.seed + 2 + s) - 0.5
            px_ = (i + 0.5 + jitter * jx) / n
            py_ = (j + 0.5 + jitter * jy) / n
            d = np.sqrt(((X - px_) * n) ** 2 + ((Y - py_) * n) ** 2)
            sec = d < best
            second = np.where(sec, best, np.minimum(second, d))
            cid = np.where(sec, wi * N + wj, cid)
            cxw = np.where(sec, px_, cxw)
            cyw = np.where(sec, py_, cyw)
            best = np.where(sec, d, best)
    return cid, cxw, cyw, best, second


def _wave(a):
    """Copacabana crest profile over phase a (radians): a sine flattened by
    tanh, so crests are round and broad and the flanks steep."""
    if CAL_SQUARE <= 0:
        return np.sin(a)
    return np.tanh(CAL_SQUARE * np.sin(a)) / np.tanh(CAL_SQUARE)


def calcadao_band(X, Y, axis):
    """True where the world point (X, Y) is on a black band. `axis` "x":
    the waves run along world x (bands stacked along y), "y": along y."""
    along, across = (X, Y) if axis == "x" else (Y, X)
    b = across - CAL_AMP * _wave(2 * np.pi * along / CAL_WAVE)
    return np.mod(b / (2 * CAL_BAND), 1.0) < 0.5


def calcadao(t, axis, ox, oy):
    """Copacabana wave mosaic (pedra portuguesa): small irregular black
    basalt and white limestone setts. Tile (ox, oy) of the 4 x 4 period, so
    the frames meet seamlessly in world space."""
    cid, cxw, cyw, best, second = _world_voronoi(t, CAL_STONES, ox, oy, CAL_PERIOD)
    dark = calcadao_band(cxw, cyw, axis)
    tone = 0.86 + 0.22 * ihash(cid, seed=t.seed + 5)
    col = np.where(dark[:, None], C(*CAL_DARK), C(*CAL_LIGHT)) * tone[:, None]
    # a few warm, rust-stained and greyish stones like the drawing's specks
    odd = ihash(cid, seed=t.seed + 6)
    col = np.where(((odd > 0.94) & ~dark)[:, None], col * C(1.02, 0.9, 0.76), col)
    col = np.where(((odd > 0.95) & dark)[:, None], col * C(1.5, 1.25, 1.0), col)
    col = np.where(((odd < 0.04) & ~dark)[:, None], col * 0.84, col)
    # rounded setts: darker towards each stone's rim, lit on the upper-left
    col *= (0.82 + 0.2 * smooth(second - best, 0.0, 0.45))[:, None]
    X = t.x + ox
    Y = t.y + oy
    rel = (X - cxw) + (Y - cyw)
    col = np.where((rel < -0.02)[:, None] & ((second - best) > 0.25)[:, None], col * 1.05, col)
    # mortar joints: sandy grey between the setts
    gap = (second - best) < 0.15
    gcol = mix(C(*CAL_LIGHT), C(*CAL_DARK), 0.5) * 0.85
    col = np.where(gap[:, None], gcol * (0.9 + 0.2 * t.h(2))[:, None], col)
    # grime in broad world-periodic blotches and fine texel grit
    g = fbm2(X / CAL_PERIOD, Y / CAL_PERIOD, 6, 3, t.seed + 9)
    col = mix(col, col * 0.8 + C(10, 7, 2), 0.55 * smooth(g, 0.55, 0.8))
    col *= (0.95 + 0.08 * t.h(3))[:, None]
    return col


def ballast(t):
    """Railway ballast (brita): angular grey crushed stone, rust-tinted dust.
    The lattice is periodic per tile and shared by every track frame, so
    track, crossings and plain ballast meet without seams."""
    n = 16
    gx = np.floor(t.x * n).astype(int)
    gy = np.floor(t.y * n).astype(int)
    best = np.full(t.N, 9.0)
    second = np.full(t.N, 9.0)
    bid = np.zeros(t.N, np.int64)
    rx = np.zeros(t.N)
    ry = np.zeros(t.N)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            cx, cy = gx + dx, gy + dy
            wx, wy = np.mod(cx, n), np.mod(cy, n)
            # stones away from the tile edge move per variant (edge ones are
            # shared, so every variant meets every other one seamlessly)
            vs = np.where((wx > 0) & (wx < n - 1) & (wy > 0) & (wy < n - 1), 100 * (t.var + 1), 0)
            px_ = (cx + 0.12 + 0.76 * ihash(wx, wy, seed=t.seed + 1 + vs)) / n
            py_ = (cy + 0.12 + 0.76 * ihash(wx, wy, seed=t.seed + 2 + vs)) / n
            ddx = (t.x - px_) * n
            ddy = (t.y - py_) * n
            # rotated Chebyshev metric: faceted, angular stones
            a = ihash(wx, wy, seed=t.seed + 3 + vs) * np.pi
            u = ddx * np.cos(a) + ddy * np.sin(a)
            v = -ddx * np.sin(a) + ddy * np.cos(a)
            d = np.maximum(np.abs(u) * 1.15, np.abs(v)) + 0.25 * np.sqrt(u * u + v * v)
            sec = d < best
            second = np.where(sec, best, np.minimum(second, d))
            bid = np.where(sec, wx * n + wy + 1000 * vs, bid)
            rx = np.where(sec, ddx, rx)
            ry = np.where(sec, ddy, ry)
            best = np.where(sec, d, best)
    pal = np.array([[118, 118, 116], [96, 96, 98], [138, 136, 130], [80, 80, 82], [110, 104, 96], [126, 124, 120]], float)
    k = (ihash(bid, seed=t.seed + 4) * len(pal)).astype(int) % len(pal)
    col = pal[k] * (0.86 + 0.2 * ihash(bid, seed=t.seed + 5))[:, None]
    # facets: lit towards the upper-left of each stone, shaded opposite
    col *= (1.0 - 0.16 * np.clip(rx + ry, -1, 1))[:, None]
    gap = (second - best) < 0.1
    col = np.where(gap[:, None], col * 0.42, col)
    col *= (0.93 + 0.1 * t.h(1))[:, None]
    rust = smooth(t.n(3, 2, 7, shared=True), 0.5, 0.75)
    col = mix(col, col * C(1.0, 0.86, 0.72), 0.5 * rust)
    return col


SLEEPER = (142, 138, 128)
RAIL_GAUGE = 0.29     # tiles from the track centre to each rail
RAIL_W = 0.034        # tiles: half width of a rail head
SLEEPERS = ((0.25, 0.11), (0.75, 0.11))   # (centre along the track, half width)


def track(t, axis, var=0, crossing=False):
    """One track centred in the tile, along world `axis`: two steel rails on
    concrete sleepers in ballast, or (crossing) embedded in asphalt."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    along, across = (t.x, t.y) if axis == "x" else (t.y, t.x)
    if crossing:
        col = asphalt(t)
        # flangeway grooves on the inside of each rail and a worn band
        for side in (-1, 1):
            g = np.abs(across - (0.5 + side * (RAIL_GAUGE - RAIL_W - 0.022))) < 0.016
            col = np.where(g[:, None], C(26, 26, 28), col)
        wear = (np.abs(across - 0.5) < RAIL_GAUGE + 0.06)
        col = np.where(wear[:, None], col * 1.06, col)
    else:
        col = ballast(t)
        cross = np.abs(across - 0.5) < 0.43
        for c, hw in SLEEPERS:
            d = np.abs(((along - c + 0.5) % 1.0) - 0.5)
            m = (d < hw) & cross
            sl = C(*SLEEPER) * (0.9 + 0.12 * t.h(4))[:, None]
            # bevelled edges: light on the upper-left edge, shadow below
            edge_lo = (d > hw - 0.022) & (((along - c + 0.5) % 1.0) - 0.5 > 0)
            edge_hi = (d > hw - 0.018) & (((along - c + 0.5) % 1.0) - 0.5 < 0)
            sl = np.where(edge_lo[:, None], sl * 0.72, sl)
            sl = np.where(edge_hi[:, None], sl * 1.1, sl)
            col = np.where(m[:, None], sl, col)
            # shadow the sleeper casts on the ballast (down-right)
            sh = (((along - c + 0.5) % 1.0) - 0.5 > hw) & (((along - c + 0.5) % 1.0) - 0.5 < hw + 0.03) & cross
            col = np.where(sh[:, None], col * 0.7, col)
            ends = cross & (d < hw) & (np.abs(across - 0.5) > 0.405)
            col = np.where(ends[:, None], col * 0.84, col)
        # rust dust along the rails
        dust = np.abs(np.abs(across - 0.5) - RAIL_GAUGE) < 0.09
        col = np.where(dust[:, None], col * C(0.96, 0.86, 0.76), col)
    for side in (-1, 1):
        r0 = 0.5 + side * RAIL_GAUGE
        off = across - r0
        base = np.abs(off) < RAIL_W + 0.012                  # rail foot
        head = np.abs(off) < RAIL_W
        top = np.abs(off + 0.006) < 0.012                     # polished running band
        col = np.where(base[:, None], C(70, 64, 58), col)
        col = np.where(head[:, None], C(104, 100, 96), col)
        col = np.where(top[:, None], C(176, 176, 172) * (0.94 + 0.08 * t.h(6))[:, None], col)
        if not crossing:
            # shadow of the rail on the down-right side, clips on the sleepers
            sh = (off > RAIL_W + 0.012) & (off < RAIL_W + 0.045)
            col = np.where(sh[:, None], col * 0.68, col)
            for c, hw in SLEEPERS:
                d = np.abs(((along - c + 0.5) % 1.0) - 0.5)
                clip = (d < 0.035) & (np.abs(np.abs(off) - RAIL_W - 0.03) < 0.02)
                col = np.where(clip[:, None], C(40, 38, 36), col)
    if var == 1 and not crossing:
        # weeds in the ballast and an oil drip between the rails
        w = t.blobs(rng, 2, 0.05, 0.08, 0.15, 0.85)
        weeds = (w > 0.3) & (t.h(9) > 0.45) & (np.abs(across - 0.5) > RAIL_GAUGE + 0.06)
        col = np.where(weeds[:, None], C(70, 88, 44) * (0.75 + 0.45 * t.h(8))[:, None], col)
        oil = t.blobs(rng, 1, 0.06, 0.1, 0.35, 0.65)
        col = mix(col, col * 0.55, 0.8 * oil * (np.abs(across - 0.5) < 0.2))
    return col


def platform(t, edge=None):
    """Metro platform: light concrete slabs on a half-metre grid; `edge`
    (n/e/s/w) adds the yellow tactile safety strip and the coping along
    that side of the tile."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    n = 2
    ix = np.floor(t.x * n).astype(int)
    iy = np.floor(t.y * n).astype(int)
    pal = [(170, 164, 154), (162, 156, 148), (176, 170, 158), (158, 154, 146)]
    col = _stone_tone(t, (np.mod(ix, n), np.mod(iy, n)), np.zeros(t.N, bool), pal)
    col *= (0.96 + 0.06 * t.h(1))[:, None]
    col = np.where((t.h(5) > 0.985)[:, None], col * 0.84, col)
    fu = t.x * n - ix
    fv = t.y * n - iy
    col = _bevel(col, fu, fv, PX * n, PX * n, 0.9, 1.04)
    gap = (fu < PX * n) | (fv < PX * n)
    col = np.where(gap[:, None], C(118, 114, 108), col)
    if t.var == 1:
        w = t.blobs(rng, 2, 0.06, 0.12)
        col = mix(col, col * 0.8 + C(6, 4, 2), w * 0.6)
    if t.var == 2:
        segs = t.crack(rng, (0.3, 0.35), 0.5, 0.45, 1)
        col = np.where(t.lines(segs)[:, None], col * 0.7, col)
        gum = (t.h(11) > 0.993) & t.interior(0.08)
        col = np.where(gum[:, None], C(90, 88, 84), col)
    if edge:
        # distance into the tile from the chosen side
        e = {"n": t.y, "s": 1 - t.y, "w": t.x, "e": 1 - t.x}[edge]
        along = t.x if edge in ("n", "s") else t.y
        coping = e < 0.07
        strip = (e >= 0.1) & (e < 0.29)
        yel = C(196, 160, 46) * (0.92 + 0.1 * t.h(7))[:, None]
        # tactile dots in a square grid, lit on their upper-left
        dg = 16
        du = (along * dg) % 1.0
        dv = ((e - 0.1) * dg) % 1.0
        dot = (np.abs(du - 0.5) < 0.24) & (np.abs(dv - 0.5) < 0.24)
        dot_sh = (np.abs(du - 0.62) < 0.2) & (np.abs(dv - 0.62) < 0.2) & ~dot
        ycol = np.where(dot[:, None], yel * 1.12, yel)
        ycol = np.where(dot_sh[:, None], yel * 0.78, ycol)
        wear = smooth(t.n(7, 2, 3, shared=True), 0.55, 0.8)
        ycol = mix(ycol, ycol * 0.82 + C(14, 12, 8), 0.6 * wear)
        col = np.where(strip[:, None], ycol, col)
        col = np.where(((e >= 0.29) & (e < 0.3))[:, None] | ((e >= 0.095) & (e < 0.1))[:, None], col * 0.82, col)
        cop = C(188, 184, 174) * (0.94 + 0.08 * t.h(8))[:, None]
        cop = np.where((e < 0.015)[:, None], cop * 0.7, cop)
        col = np.where(coping[:, None], cop, col)
        col = np.where(((e >= 0.07) & (e < 0.08))[:, None], col * 0.76, col)
    return col


def vermelhao(t):
    """Cimento queimado vermelho: smooth, polished red cement floor of the
    favela houses with a waxed sheen and soft worn areas. No distinct marks:
    with only two variants any stroke would repeat like a stamp."""
    base = C(124, 50, 38)
    col = mix(base * 0.92, base * 1.05, smooth(t.n(3, 3, 1), 0.25, 0.75))
    col = mix(col, base * 1.12 + C(6, 6, 4), 0.3 * smooth(t.n(6, 2, 2), 0.62, 0.85))   # waxed sheen
    col *= (0.975 + 0.04 * t.h(1))[:, None]
    # fine trowel swirls, barely there
    sw = np.sin(2 * np.pi * (5 * t.x + 3 * t.y + 0.6 * t.n(2, 2, 4, shared=True)))
    col *= (1.0 + 0.015 * sw)[:, None]
    # worn, paler areas where feet pass (soft, noise driven)
    worn = smooth(t.n(2, 3, 11), 0.6, 0.8)
    col = mix(col, C(140, 80, 62) * (0.95 + 0.06 * t.h(4))[:, None], 0.22 * worn)
    # tiny pits in the burnt cement
    col = np.where(((t.h(5) > 0.996) & t.interior(0.04))[:, None], col * 0.84, col)
    return col


def contrapiso(t):
    """Rough cement screed (contrapiso): coarse sand grain, faint trowel
    arcs, damp patches and a few dried mortar specks."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = mix(C(106, 104, 98), C(120, 118, 110), smooth(t.n(4, 3, 1), 0.25, 0.75))
    col *= (0.9 + 0.16 * t.h(1))[:, None]
    col = np.where((t.h(2) > 0.975)[:, None], col * 1.15, col)
    col = np.where((t.h(2) < 0.02)[:, None], col * 0.78, col)
    # trowel arcs: faint concentric swirls
    for k in range(3):
        cx, cy = rng.uniform(0.2, 0.8, 2)
        r = np.sqrt((t.x - cx) ** 2 + (t.y - cy) ** 2)
        arc = (np.abs((r * 14) % 1.0 - 0.5) < 0.07) & (r < 0.24) & t.interior(0.06)
        col = np.where(arc[:, None], col * 1.02, col)
    damp = smooth(t.n(3, 2, 5), 0.62, 0.8)
    col = mix(col, col * 0.86, 0.5 * damp)
    speck = (t.h(6) > 0.9975) & t.interior(0.05)
    col = np.where(speck[:, None], C(138, 134, 124), col)
    return col


def beco(t, gutter="x"):
    """Favela alley (beco): worn concrete with dirt and moss patches, a
    faint hairline crack and a shallow concrete drainage channel along the
    alley's centre (`gutter` x or y, None for none)."""
    rng = np.random.default_rng(t.seed * 10 + t.var)
    col = mix(C(96, 94, 88), C(112, 109, 100), smooth(t.n(4, 3, 1), 0.25, 0.75))
    col *= (0.92 + 0.12 * t.h(1))[:, None]
    col = np.where((t.h(2) > 0.975)[:, None], col * 0.84, col)
    dirt = smooth(t.n(3, 3, 2), 0.58, 0.8)
    col = mix(col, C(96, 78, 56) * (0.92 + 0.14 * t.h(3))[:, None], 0.55 * dirt)
    # one faint hairline crack (kept low-contrast so repeats do not show)
    segs = t.crack(rng, tuple(rng.uniform(0.3, 0.7, 2)), rng.uniform(0, 6.28), 0.22, 0)
    col = np.where(t.lines(segs)[:, None], col * 0.84, col)
    mossy = smooth(t.n(5, 2, 6), 0.66, 0.8)
    col = mix(col, col * 0.78 + C(12, 20, 4), 0.55 * mossy)
    if gutter:
        across = t.y if gutter == "x" else t.x
        d = np.abs(across - 0.5)
        hw = 0.1
        ch = d < hw
        prof = np.clip(d / hw, 0, 1)
        wet = smooth(t.n(6, 2, 8, shared=True), 0.35, 0.7)
        gc = mix(C(62, 62, 58), C(92, 90, 84), prof ** 1.5) * (0.92 + 0.12 * t.h(7))[:, None]
        gc = np.where((d < 0.035)[:, None], mix(gc, C(40, 46, 44), 0.75 * wet[:, None]), gc)
        col = np.where(ch[:, None], gc, col)
        # the channel's lit and shaded lips (light from the upper-left)
        side = across - 0.5
        col = np.where(((d >= hw) & (d < hw + 0.02) & (side > 0))[:, None], col * 1.14, col)
        col = np.where(((d >= hw) & (d < hw + 0.02) & (side < 0))[:, None], col * 0.8, col)
        slime = (d < hw + 0.03) & (d > hw - 0.03) & (t.h(9) > 0.7) & (wet > 0.45)
        col = np.where(slime[:, None], C(64, 80, 44), col)
    litter = (t.h(10) > 0.997) & t.interior(0.05)
    col = np.where(litter[:, None], C(150, 140, 120), col)
    return col


for _i in range(CAL_PERIOD):
    for _j in range(CAL_PERIOD):
        _f("calcadao_x_p%d%d" % (_i, _j), 70, lambda t, i=_i, j=_j: calcadao(t, "x", i, j), _i * 4 + _j)
for _i in range(CAL_PERIOD):
    for _j in range(CAL_PERIOD):
        _f("calcadao_y_p%d%d" % (_i, _j), 70, lambda t, i=_i, j=_j: calcadao(t, "y", i, j), 16 + _i * 4 + _j)
for _v in range(2):
    _f("trilho_x_%d" % _v, 71, lambda t, v=_v: track(t, "x", v), _v)
for _v in range(2):
    _f("trilho_y_%d" % _v, 71, lambda t, v=_v: track(t, "y", v), _v)
_f("trilho_cruz_x", 19, lambda t: track(t, "x", crossing=True), 7)
_f("trilho_cruz_y", 19, lambda t: track(t, "y", crossing=True), 8)
for _v in range(2):
    _f("brita_%d" % _v, 71, ballast, _v + 2)
for _v in range(3):
    _f("plataforma_%d" % _v, 72, platform, _v)
for _e in ("n", "e", "s", "w"):
    _f("plataforma_borda_%s" % _e, 72, lambda t, e=_e: platform(t, e), 0)
for _v in range(2):
    _f("piso_vermelhao_%d" % _v, 73, vermelhao, _v)
for _v in range(2):
    _f("contrapiso_%d" % _v, 74, contrapiso, _v)
for _v in range(3):
    _f("beco_%d" % _v, 75, lambda t: beco(t, "x"), _v)
# extras beyond the brief: the alley with its channel along world y, and
# the same alley concrete without a channel (wide alleys, junctions)
for _v in range(3):
    _f("beco_y_%d" % _v, 75, lambda t: beco(t, "y"), _v)
for _v in range(2):
    _f("beco_liso_%d" % _v, 75, lambda t: beco(t, None), _v + 3)


# ---- roofs: laje, fibre-cement, zinc, train roof -------------------------
def laje(t):
    """Laje: the raw cast-concrete roof slab of a favela house, used as a
    terrace: pale weathered concrete, formwork board prints, soft rain and
    mould stains and a little rust bleeding from the rebar. A roof frame is
    the same on every cell, so it carries no distinct marks (a crack would
    repeat like a stamp). The rebar stubs stand at the house corners:
    wall overlay frames pilar_*."""
    col = mix(C(146, 140, 128), C(164, 157, 143), smooth(t.n(4, 3, 1), 0.25, 0.75))
    col *= (0.93 + 0.1 * t.h(1))[:, None]
    col = np.where((t.h(2) > 0.982)[:, None], col * 0.82, col)          # pores
    board = (t.y * 3) % 1.0                                             # formwork boards
    col = np.where((board < 0.03)[:, None], col * 0.93, col)
    col *= (0.985 + 0.03 * ihash(np.floor(t.y * 3).astype(int) % 3, 0, seed=t.seed))[:, None]
    stain = smooth(t.n(3, 3, 4), 0.58, 0.8)
    col = mix(col, C(92, 92, 84), 0.42 * stain)                       # rain / mould
    rust = smooth(t.n(7, 2, 5), 0.74, 0.86) * (t.h(3) > 0.3)
    col = mix(col, C(140, 96, 62), 0.35 * rust)
    return col


def corrugated(t, k, depth):
    """Shading of corrugated sheets with `k` waves per tile running down the
    slope (constant x), lit from the upper-left; returns (shade, phase)."""
    ph = (t.x * k) % 1.0
    return 1.0 + depth * np.sin(2 * np.pi * ph), ph


def fibrocimento(t):
    """Grey corrugated fibre-cement sheets: chalky grey, black mould
    streaks, lichen, overlapping sheet rows and fixing screws."""
    sh, ph = corrugated(t, 6, 0.16)
    col = mix(C(142, 142, 136), C(156, 155, 148), smooth(t.n(4, 2, 1), 0.3, 0.7))
    col = col * sh[:, None]
    lap = (t.y % 0.5) < 0.03                       # lower edge of each sheet row
    col = np.where(lap[:, None], col * 0.74, col)
    col = np.where((((t.y % 0.5) >= 0.03) & ((t.y % 0.5) < 0.05))[:, None], col * 1.06, col)
    screw = (np.abs(ph - 0.25) < 0.06) & (np.abs((t.y % 0.5) - 0.09) < 0.025) & \
        ((np.floor(t.x * 6).astype(int) % 2) == 0)
    col = np.where(screw[:, None], C(96, 96, 92), col)
    mould = smooth(t.n(5, 3, 3), 0.55, 0.8) * (0.6 + 0.4 * vnoise2a(t.x, t.y * 0.25, 24, 1, t.seed + 3))
    col = mix(col, C(62, 64, 60), 0.6 * mould)
    lichen = smooth(t.n(6, 2, 6), 0.7, 0.82) * (t.h(4) > 0.35)
    col = mix(col, C(150, 146, 104), 0.5 * lichen)
    col *= (0.95 + 0.08 * t.h(1))[:, None]
    return col


def zinco(t):
    """Rusty corrugated metal (zinco): tight waves, grey galvanised sheets
    of different age eaten by brown rust running down the slope, nail rows
    and a few pin holes."""
    sh, ph = corrugated(t, 10, 0.22)
    metal = mix(C(118, 120, 118), C(132, 134, 130), smooth(t.n(5, 2, 7), 0.3, 0.7))
    rust = smooth(t.n(3, 3, 1), 0.32, 0.62)
    streak = vnoise2a(t.x * 4, t.y * 0.5, 8, 2, t.seed + 5)
    rc = mix(C(112, 66, 40), C(138, 88, 54), t.h(2)[:, None])
    rc = mix(rc, C(84, 56, 40), smooth(t.n(6, 2, 8), 0.6, 0.8)[:, None])
    col = mix(metal, rc, np.clip(rust * (0.6 + 0.5 * streak), 0, 1))
    col = col * sh[:, None]
    seam = (t.x % 0.5) < 0.02
    col = np.where(seam[:, None], col * 0.72, col)
    nails = (np.abs(ph - 0.25) < 0.08) & (np.abs((t.y % 0.5) - 0.08) < 0.022)
    col = np.where(nails[:, None], C(70, 60, 54), col)
    hole = (t.h(6) > 0.9985) & t.interior(0.08)
    col = np.where(hole[:, None], C(30, 24, 22), col)
    col *= (0.94 + 0.1 * t.h(1))[:, None]
    return col


def trem_teto(t, vent=True):
    """Roof of a metro car: white painted metal with faint transverse ribs
    (world x), grime along the panel seams and, with `vent`, a round
    louvred ventilation fan in a grey housing in the middle of the cell."""
    col = mix(C(206, 208, 204), C(220, 222, 218), smooth(t.n(4, 2, 1), 0.3, 0.7))
    rib = (t.x * 4) % 1.0
    col = np.where((rib < 0.04)[:, None], col * 0.9, col)
    col = np.where(((rib >= 0.04) & (rib < 0.07))[:, None], col * 1.04, col)
    grime = smooth(t.n(5, 3, 2), 0.52, 0.8)
    col = mix(col, C(132, 132, 126), 0.45 * grime)
    soot = smooth(t.n(3, 2, 3, shared=True), 0.6, 0.8)
    col = mix(col, C(150, 148, 140), 0.3 * soot)
    if vent:
        d = np.maximum(np.abs(t.x - 0.5), np.abs(t.y - 0.5))
        box = d < 0.27
        col = np.where(box[:, None], C(150, 152, 150), col)
        col = np.where(((d >= 0.27) & (d < 0.3) & ((t.x + t.y) > 1.0))[:, None], col * 0.7, col)
        col = np.where(((d >= 0.25) & (d < 0.27))[:, None], C(178, 180, 178), col)
        r = np.sqrt((t.x - 0.5) ** 2 + (t.y - 0.5) ** 2)
        fan = r < 0.2
        louv = ((t.x - t.y) * 18) % 1.0 < 0.5
        col = np.where(fan[:, None], np.where(louv[:, None], C(58, 60, 62), C(96, 98, 100)), col)
        col = np.where((fan & (r > 0.18))[:, None], C(70, 72, 74), col)
        col = np.where((r < 0.04)[:, None], C(120, 122, 124), col)
    col *= (0.97 + 0.05 * t.h(1))[:, None]
    return col


ROOFS += [
    ("laje", 47, laje),
    ("fibrocimento", 48, fibrocimento),
    ("zinco", 49, zinco),
    ("trem_teto", 50, trem_teto),
    # extra: the same train roof without the fan, for cells off the centre line
    ("trem_teto_liso", 50, lambda t: trem_teto(t, vent=False)),
]


def _downsample(a):
    """(FH*HD*SS, FW*HD*SS, ...) samples -> (FH*HD, FW*HD, ...) texel means."""
    h, w = FH * HD, FW * HD
    return a.reshape((h, SS, w, SS) + a.shape[2:]).mean(axis=(1, 3))


def render_tile(seed, fn, var=0, rim=False):
    """HD RGBA frame. Floors are opaque over the whole frame (the game draws
    the diamond only); roofs (rim=True) are the diamond grown by one texel,
    anti-aliased, since they are drawn as rectangles that overlap a little."""
    t = Tile(seed, var)
    col = fn(t)
    if rim:
        # slightly darker 2px rim so a roof reads as one panelled surface
        sxe = np.minimum.reduce([t.x * 32, (1 - t.x) * 32, t.y * 32, (1 - t.y) * 32])
        col = np.where((sxe < 1.0)[:, None], col * 0.84, col)
        col = np.where(((sxe >= 1.0) & (sxe < 2.0))[:, None], col * 0.92, col)
    lum = (col @ np.array([0.3, 0.55, 0.15]))[:, None]
    col = lum + (col - lum) * 0.82   # keep the ground desaturated
    D = HD * SS
    rgb = _downsample(col.reshape(FH * D, FW * D, 3))
    if rim:
        e = 1.0 / (32 * HD)            # one texel, in tile units
        grown = (t.x >= -e) & (t.x < 1 + e) & (t.y >= -e) & (t.y < 1 + e)
        alpha = _downsample(grown.reshape(FH * D, FW * D).astype(np.float64))
    else:
        alpha = np.ones(rgb.shape[:2])
    out = np.zeros(rgb.shape[:2] + (4,), np.uint8)
    out[..., :3] = np.clip(np.rint(rgb), 0, 255)
    out[..., 3] = np.clip(np.rint(alpha * 255), 0, 255)
    return out


def build_floors():
    return [(n, render_tile(s, f, v)) for n, s, f, v in FLOORS]


def build_roofs():
    return [(n, render_tile(s, f, 0, rim=True)) for n, s, f in ROOFS]
