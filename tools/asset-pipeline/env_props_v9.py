"""Prop voxel models added in v0.9 (asset contract section 2.4): Brazilian
beach, street market (feira), bakery (padaria), bar (boteco) and food carts.

Modelled after the player's reference sheets (beach kiosks, umbrellas,
loungers, surfboards, volleyball net, coconut palms, lifeguard tower, feira
stalls, carts, padaria display counters, boteco tables and crates, and the
PADARIA / BOTECO storefront signs). Same conventions as env_props: r0 front
faces world +y, footprint x in [0, 16*fx), y in [0, 16*fy), z up from the
floor, 16 voxels per metre.

Registered after every earlier prop module. Each builder reseeds the model
from the prop's *name* (`prop9`), so these props render the same whatever
is registered before them (the per-prop seed of env_props.build_props is
1000 + registration index), and no earlier prop changes.

Speed: the props here are built from many small parts, so the helpers work
on the sub-box of cells a part can touch (`_sub`, `fput`, `Local`) instead
of on masks over the whole grid like env_kit.Model.box.

Sign text is rasterised at generation time from the bitmap font `FONT`
(no font files).
"""
import zlib

import numpy as np

from env_kit import R, ihash
from env_props import prop, wear

# every prop of this module, in registration order (previews, checks, tests)
NAMES = []

# ---------------------------------------------------------------------------
# colour: the reference sheets are bright; the city is muted. One knob mutes
# every colour of this module towards grey and a little darker.
# ---------------------------------------------------------------------------
SAT = 0.86
VAL = 0.93


def C(rgb, sat=None, val=None):
    """Muted version of a reference colour (luma kept, saturation scaled)."""
    a = np.asarray(rgb, float)
    s = SAT if sat is None else sat
    v = VAL if val is None else val
    g = 0.299 * a[0] + 0.587 * a[1] + 0.114 * a[2]
    return tuple(float(x) for x in np.clip((g + (a - g) * s) * v, 0, 255))


def mul(col, f):
    return tuple(float(x) for x in np.clip(np.asarray(col, float) * f, 0, 255))


def mix(a, b, t):
    return tuple(float(x) for x in np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t)


# reference colours sampled from the sheets (then muted by C)
RED = C((221, 65, 46))
RED_D = C((172, 35, 29))
WHITE = C((238, 234, 224))
CREAM = C((240, 222, 190))
YEL_P = C((242, 198, 38))          # yellow plastic (chairs, tables)
YEL_D = C((210, 146, 18))
BLUE_S = C((54, 107, 211))         # lounger stripes
WOOD_L = C((214, 138, 52))
WOOD_M = C((167, 92, 32))
WOOD_D = C((108, 56, 24))
WOOD_G = C((120, 96, 70))          # grey weathered wood
STEEL = C((168, 170, 172))
STEEL_D = C((104, 108, 112))
CHROME = C((196, 198, 200))
DARK = (44, 38, 34)
TYRE = (36, 36, 38)
GLINT = C((214, 232, 236))
GLASS_F = C((128, 160, 168))       # glass frame tint / pane edges

# produce
BANANA = C((242, 196, 30))
ORANGE_F = C((232, 128, 34))
TOMATO = C((214, 48, 30))
LEMON = C((226, 212, 62))
LIME = C((116, 168, 42))
GREEN_V = C((58, 128, 40))
GREEN_L = C((112, 168, 56))
PURPLE = C((92, 44, 96))
MELON = C((226, 202, 104))
W_RIND = C((44, 96, 44))
W_FLESH = C((222, 62, 60))
PINE = C((204, 152, 54))
LEAF = C((70, 122, 40))
CARROT = C((236, 122, 30))
PEPPER_G = C((60, 140, 50))

# bakery
BREAD = C((216, 150, 62))
BREAD_D = C((168, 98, 34))
BREAD_L = C((238, 194, 112))
COXINHA = C((214, 132, 50))
PASTEL = C((232, 176, 86))
KIBE = C((150, 84, 38))

# glass bottles
G_GREEN = C((40, 98, 46))
G_BROWN = C((104, 56, 22))
G_AMBER = C((190, 112, 30))
G_CLEAR = C((176, 198, 192))
G_BLUE = C((60, 92, 152))
G_RED = C((150, 34, 34))
BOTTLES = [G_GREEN, G_BROWN, G_AMBER, G_CLEAR, G_BROWN, G_GREEN, G_AMBER, G_RED]
LABELS = [C((236, 226, 196)), C((210, 60, 40)), C((236, 200, 70)), C((250, 250, 240)), C((60, 90, 150))]
CAPS = [C((200, 176, 70)), C((190, 40, 30)), C((200, 200, 196)), C((40, 40, 40))]


# ---------------------------------------------------------------------------
# registration
# ---------------------------------------------------------------------------
def prop9(name, rot=4, foot=(1, 1), h=32, pad=0):
    """env_props.prop, plus a noise seed taken from the prop name so the
    model does not depend on how many props were registered before it."""
    def deco(fn):
        seed = 9000 + zlib.crc32(name.encode("ascii")) % 50000

        def build(m, r):
            m.seed = seed
            m.rng = np.random.default_rng(seed)
            fn(m, r)
        build.__name__ = fn.__name__
        build.__doc__ = fn.__doc__
        prop(name, rot=rot, foot=foot, h=h, pad=pad)(build)
        NAMES.append(name)
        return fn
    return deco


# ---------------------------------------------------------------------------
# fast sub-box primitives
# ---------------------------------------------------------------------------
def _span(m, lo, hi, axis):
    n = m.shape[axis]
    i0 = int(np.floor((lo - m.org[axis]) * R))
    i1 = int(np.ceil((hi - m.org[axis]) * R))
    return max(0, i0), min(n, i1)


def _sub(m, x0, y0, z0, x1, y1, z1):
    """Slices of the cells inside the world-voxel box (None when empty)."""
    a = _span(m, x0, x1, 0)
    b = _span(m, y0, y1, 1)
    c = _span(m, z0, z1, 2)
    if a[0] >= a[1] or b[0] >= b[1] or c[0] >= c[1]:
        return None
    return (slice(*a), slice(*b), slice(*c))


def fput(m, sl, mask, col, n=0.05, mat=1, emit=False, paint=False):
    """Model.put restricted to the cells `sl` (mask has the sub-box shape).
    `col` is an RGB tuple or an (N, 3) array for the cells of `mask`."""
    if sl is None:
        return
    if paint:
        mask = mask & (m.m[sl] > 0)
    idx = np.nonzero(mask)
    cnt = len(idx[0])
    if cnt == 0:
        return
    a = np.asarray(col, float)
    c = a.reshape(cnt, 3).copy() if a.ndim == 2 else np.broadcast_to(a, (cnt, 3)).copy()
    if n:
        c = c * (1.0 + n * (2.0 * m.rng.random(cnt) - 1.0))[:, None]
    m.m[sl][idx] = mat
    m.c[sl][idx] = c
    m.e[sl][idx] = emit


class Local:
    """A builder frame on Model `m`: origin (cx, cy), local v = forward
    (`fwd`, a unit vector or an angle in radians from +y towards +x...),
    u = right of forward (for forward +y that is +x, as in r0), z up.
    Shapes take local coordinates; colours may be callables f(U, V, Z) of
    the local coordinates of the selected cells."""

    def __init__(self, m, cx=0.0, cy=0.0, fwd=(0.0, 1.0)):
        self.m, self.cx, self.cy = m, float(cx), float(cy)
        f = np.asarray(fwd, float)
        f = f / np.linalg.norm(f)
        self.f = (float(f[0]), float(f[1]))
        self.rt = (float(f[1]), float(-f[0]))

    def p(self, u, v):
        return (self.cx + u * self.rt[0] + v * self.f[0], self.cy + u * self.rt[1] + v * self.f[1])

    def _wbox(self, u0, v0, u1, v1):
        pts = [self.p(u, v) for u in (u0, u1) for v in (v0, v1)]
        xs = [q[0] for q in pts]
        ys = [q[1] for q in pts]
        return min(xs), min(ys), max(xs), max(ys)

    def put(self, u0, v0, z0, u1, v1, z1, fn, col, n=0.05, mat=1, emit=False, paint=False, cut=False):
        x0, y0, x1, y1 = self._wbox(u0, v0, u1, v1)
        m = self.m
        sl = _sub(m, x0 - 0.01, y0 - 0.01, z0, x1 + 0.01, y1 + 0.01, z1)
        if sl is None:
            return
        X, Y, Z = m.X[sl], m.Y[sl], m.Z[sl]
        dx, dy = X - self.cx, Y - self.cy
        U = dx * self.rt[0] + dy * self.rt[1]
        V = dx * self.f[0] + dy * self.f[1]
        mask = (U > u0) & (U < u1) & (V > v0) & (V < v1) & (Z > z0) & (Z < z1)
        if fn is not None:
            mask &= fn(U, V, Z)
        if cut:
            m.m[sl][mask] = 0
            m.e[sl][mask] = False
            return
        if paint:
            mask &= m.m[sl] > 0
        if callable(col):
            if not mask.any():
                return
            col = np.asarray(col(U[mask], V[mask], Z[mask]), float).reshape(-1, 3)
        fput(m, sl, mask, col, n=n, mat=mat, emit=emit)

    def box(self, u0, v0, z0, u1, v1, z1, col, **kw):
        self.put(u0, v0, z0, u1, v1, z1, None, col, **kw)

    def cut(self, u0, v0, z0, u1, v1, z1, fn=None):
        self.put(u0, v0, z0, u1, v1, z1, fn, None, cut=True)

    def ell(self, cu, cv, cz, ru, rv, rz, col, **kw):
        self.put(cu - ru, cv - rv, cz - rz, cu + ru, cv + rv, cz + rz,
                 lambda U, V, Z: ((U - cu) / ru) ** 2 + ((V - cv) / rv) ** 2 + ((Z - cz) / rz) ** 2 <= 1.0,
                 col, **kw)

    def cyl(self, cu, cv, r, z0, z1, col, **kw):
        self.put(cu - r, cv - r, z0, cu + r, cv + r, z1,
                 lambda U, V, Z: (U - cu) ** 2 + (V - cv) ** 2 <= r * r, col, **kw)

    def ring(self, cu, cv, r0, r1, z0, z1, col, **kw):
        self.put(cu - r1, cv - r1, z0, cu + r1, cv + r1, z1,
                 lambda U, V, Z: ((U - cu) ** 2 + (V - cv) ** 2 <= r1 * r1)
                 & ((U - cu) ** 2 + (V - cv) ** 2 >= r0 * r0), col, **kw)

    def cylu(self, cv, cz, r, u0, u1, col, **kw):
        """Cylinder along local u."""
        self.put(u0, cv - r, cz - r, u1, cv + r, cz + r,
                 lambda U, V, Z: (V - cv) ** 2 + (Z - cz) ** 2 <= r * r, col, **kw)

    def cylv(self, cu, cz, r, v0, v1, col, **kw):
        """Cylinder along local v."""
        self.put(cu - r, v0, cz - r, cu + r, v1, cz + r,
                 lambda U, V, Z: (U - cu) ** 2 + (Z - cz) ** 2 <= r * r, col, **kw)

    def seg(self, a, b, r, col, r1=None, **kw):
        """Capsule (tapered with r1) between local points a and b."""
        a = np.asarray(a, float)
        b = np.asarray(b, float)
        rr = max(r, r1 if r1 is not None else r)
        lo = np.minimum(a, b) - rr
        hi = np.maximum(a, b) + rr
        d = b - a
        L2 = max(float(d @ d), 1e-9)

        def fn(U, V, Z):
            t = np.clip(((U - a[0]) * d[0] + (V - a[1]) * d[1] + (Z - a[2]) * d[2]) / L2, 0, 1)
            q = (U - a[0] - t * d[0]) ** 2 + (V - a[1] - t * d[1]) ** 2 + (Z - a[2] - t * d[2]) ** 2
            rad = r if r1 is None else r + (r1 - r) * t
            return q <= rad * rad
        self.put(lo[0], lo[1], lo[2], hi[0], hi[1], hi[2], fn, col, **kw)

    def poly(self, pts, r, col, **kw):
        for a, b in zip(pts[:-1], pts[1:]):
            self.seg(a, b, r, col, **kw)


def facing(dx, dy):
    """Unit forward vector (dx, dy)."""
    v = np.array([dx, dy], float)
    return tuple(v / np.linalg.norm(v))


def hashcol(base, key, lo=0.86, hi=1.1, seed=0):
    """Colour function: base colour scaled by a hash of `key(U, V, Z)`."""
    b = np.asarray(base, float)

    def fn(U, V, Z):
        h = ihash(np.floor(key(U, V, Z)).astype(np.int64), seed=seed)
        return b[None] * (lo + (hi - lo) * h)[:, None]
    return fn


def planks(base, coord, w=2.0, seam=0.62, seed=0, lo=0.84, hi=1.08):
    """Colour function for boards `w` wide across `coord(U, V, Z)`, each a
    little different, with a dark seam between neighbours."""
    b = np.asarray(base, float)

    def fn(U, V, Z):
        c = coord(U, V, Z)
        k = np.floor(c / w).astype(np.int64)
        f = lo + (hi - lo) * ihash(k, seed=seed)
        f = np.where((c - k * w) < 0.5, f * seam, f)
        return b[None] * f[:, None]
    return fn


def stripes(cols, coord, w):
    """Colour function: bands `w` wide across coord(U, V, Z), cycling cols."""
    cs = np.asarray(cols, float)

    def fn(U, V, Z):
        k = np.floor(coord(U, V, Z) / w).astype(np.int64) % len(cs)
        return cs[k]
    return fn


# ---------------------------------------------------------------------------
# sign font: condensed bold capitals, 9 rows, 1 cell (1/32 m) per pixel
# ---------------------------------------------------------------------------
FONT = {
    "A": [".###.", "##.##", "##.##", "##.##", "#####", "##.##", "##.##", "##.##", "##.##"],
    "B": ["####.", "##.##", "##.##", "##.##", "####.", "##.##", "##.##", "##.##", "####."],
    "C": [".####", "##...", "##...", "##...", "##...", "##...", "##...", "##...", ".####"],
    "D": ["####.", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##", "####."],
    "E": ["#####", "##...", "##...", "##...", "####.", "##...", "##...", "##...", "#####"],
    "F": ["#####", "##...", "##...", "##...", "####.", "##...", "##...", "##...", "##..."],
    "H": ["##.##", "##.##", "##.##", "##.##", "#####", "##.##", "##.##", "##.##", "##.##"],
    "I": ["##"] * 9,
    "L": ["##..."] * 8 + ["#####"],
    "N": ["##..##", "###.##", "###.##", "######", "##.###", "##.###", "##..##", "##..##", "##..##"],
    "O": [".###.", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##", ".###."],
    "P": ["####.", "##.##", "##.##", "##.##", "####.", "##...", "##...", "##...", "##..."],
    "Q": [".###.", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##", "##.#.", ".##.#"],
    "R": ["####.", "##.##", "##.##", "##.##", "####.", "##.#.", "##.##", "##.##", "##.##"],
    "S": [".####", "##...", "##...", "##...", ".###.", "...##", "...##", "...##", "####."],
    "T": ["######"] + ["..##.."] * 8,
    "U": ["##.##"] * 8 + [".###."],
    " ": ["..."] * 9,
}

# large sign font: bold capitals 6 x 11 (I is 2 wide), 2-pixel strokes
FONT_L = {
    "A": [".####.", "##..##", "##..##", "##..##", "##..##", "######", "######", "##..##", "##..##", "##..##",
          "##..##"],
    "B": ["#####.", "##..##", "##..##", "##..##", "#####.", "#####.", "##..##", "##..##", "##..##", "##..##",
          "#####."],
    "C": [".#####", "##....", "##....", "##....", "##....", "##....", "##....", "##....", "##....", "##....",
          ".#####"],
    "D": ["####..", "##.##.", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##.##.",
          "####.."],
    "E": ["######", "##....", "##....", "##....", "#####.", "#####.", "##....", "##....", "##....", "##....",
          "######"],
    "I": ["##"] * 11,
    "O": [".####.", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##",
          ".####."],
    "P": ["#####.", "##..##", "##..##", "##..##", "##..##", "#####.", "##....", "##....", "##....", "##....",
          "##...."],
    "Q": [".####.", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##.###", "##..##", ".#####",
          "....##"],
    "R": ["#####.", "##..##", "##..##", "##..##", "##..##", "#####.", "####..", "##.##.", "##.##.", "##..##",
          "##..##"],
    "S": [".####.", "##..##", "##....", "##....", ".####.", "..####", "....##", "....##", "....##", "##..##",
          ".####."],
    "T": ["######", "######", "..##..", "..##..", "..##..", "..##..", "..##..", "..##..", "..##..", "..##..",
          "..##.."],
    "U": ["##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##",
          ".####."],
    " ": ["..."] * 11,
}

# beer mug icon of the BOTECO sign: w foam, y beer, g glass
MUG = [".wwwww...",
       "wwwwwwww.",
       "wwwwwww..",
       "gyyyyyg..",
       "gyyyyyggg",
       "gyyyyyg.g",
       "gyyyyyg.g",
       "gyyyyyggg",
       "gyyyyyg..",
       "gyyyyyg..",
       ".ggggg..."]


def text_bitmap(text, gap=1, font=None):
    """Bool array (rows, cols) of `text` set in `font` (default FONT)."""
    font = font or FONT
    cols = []
    for k, ch in enumerate(text):
        g = font[ch]
        if k:
            cols += [np.zeros(len(g), bool)] * gap
        for c in range(len(g[0])):
            cols.append(np.array([row[c] == "#" for row in g]))
    return np.stack(cols, 1)


def paint_bitmap(L, bm, u0, v_face, z_top, col, px=0.5):
    """Paint bool bitmap `bm` (row 0 on top) on the +v face whose outer
    surface is at v_face, left edge u0, top z_top: one cell per pixel."""
    nr, nc = bm.shape

    def fn(U, V, Z):
        ci = np.floor((U - u0) / px).astype(int)
        ri = np.floor((z_top - Z) / px).astype(int)
        ok = (ci >= 0) & (ci < nc) & (ri >= 0) & (ri < nr) & (V > v_face - px)
        out = np.zeros(U.shape, bool)
        out[ok] = bm[ri[ok], ci[ok]]
        return out
    L.put(u0, v_face - px, z_top - nr * px, u0 + nc * px, v_face + 0.01, z_top, fn, col, n=0.02, paint=True)


def text_width(text, px=0.5, font=None):
    return text_bitmap(text, font=font).shape[1] * px


def paint_text(L, text, cu, v_face, z_top, col, px=0.5, font=None):
    """Sign text centred on u = cu (reads towards +u on the +v face)."""
    bm = text_bitmap(text, font=font)
    u0 = np.floor((cu - bm.shape[1] * px / 2) * 2) / 2
    paint_bitmap(L, bm, u0, v_face, z_top, col, px)


# ---------------------------------------------------------------------------
# shared parts
# ---------------------------------------------------------------------------
def heap(rng, u0, v0, u1, v1, z0, r, layers=2, jit=0.3):
    """Ball centres heaped on the rectangle (a mound, `layers` high)."""
    pts = []
    step = 2 * r * 0.9
    for k in range(layers):
        ins = k * r * 0.95
        u = u0 + r + ins
        while u <= u1 - r - ins + 1e-6:
            v = v0 + r + ins
            while v <= v1 - r - ins + 1e-6:
                pts.append((u + rng.uniform(-jit, jit) * r, v + rng.uniform(-jit, jit) * r,
                            z0 + r * 0.85 + k * r * 1.45))
                v += step
            u += step
    return pts


def balls(L, rng, pts, r, cols, squash=0.92, n=0.05, spot=None):
    """A ball at each point, colour picked from cols; optional dark spot
    (stem end) on top."""
    for (u, v, z) in pts:
        rr = r * rng.uniform(0.88, 1.12)
        col = cols[int(rng.integers(len(cols)))]
        L.ell(u, v, z, rr, rr, rr * squash, mul(col, rng.uniform(0.92, 1.06)), n=n)
        if spot is not None:
            L.box(u - 0.26, v - 0.26, z + rr * squash - 0.5, u + 0.26, v + 0.26, z + rr * squash + 0.3, spot, n=0)


def crate(L, u0, v0, z0, u1, v1, h, col, slots=True, rim=None):
    """Open plastic market crate with hand holes and side slots."""
    L.box(u0, v0, z0, u1, v1, z0 + h, col, n=0.04)
    L.cut(u0 + 0.5, v0 + 0.5, z0 + 0.8, u1 - 0.5, v1 - 0.5, z0 + h + 0.1)
    dk = mul(col, 0.42)
    if slots:
        zz = z0 + h * 0.62
        # hand holes on the four sides
        for (a0, a1) in ((u0 + (u1 - u0) * 0.3, u0 + (u1 - u0) * 0.7),):
            L.box(a0, v0 - 0.1, zz - 0.5, a1, v1 + 0.1, zz + 0.5, dk, n=0, paint=True)
        for (a0, a1) in ((v0 + (v1 - v0) * 0.3, v0 + (v1 - v0) * 0.7),):
            L.box(u0 - 0.1, a0, zz - 0.5, u1 + 0.1, a1, zz + 0.5, dk, n=0, paint=True)
        # vertical vent slots low down
        k = u0 + 1.2
        while k < u1 - 1.4:
            L.box(k, v0 - 0.1, z0 + 0.8, k + 0.5, v1 + 0.1, z0 + h * 0.42, dk, n=0, paint=True)
            k += 1.5
        k = v0 + 1.2
        while k < v1 - 1.4:
            L.box(u0 - 0.1, k, z0 + 0.8, u1 + 0.1, k + 0.5, z0 + h * 0.42, dk, n=0, paint=True)
            k += 1.5
    L.box(u0, v0, z0 + h - 0.5, u1, v1, z0 + h, rim or mul(col, 1.08), n=0.03, paint=True)


def wood_crate(L, u0, v0, z0, u1, v1, h, col):
    """Slatted wooden fruit crate (caixote): corner posts and slats with gaps."""
    for (a, b) in ((u0, v0), (u1 - 0.8, v0), (u0, v1 - 0.8), (u1 - 0.8, v1 - 0.8)):
        L.box(a, b, z0, a + 0.8, b + 0.8, z0 + h, mul(col, 0.8), n=0.05)
    gaps = lambda U, V, Z: ((Z - z0) % 2.0) < 1.35
    grain = planks(col, lambda U, V, Z: Z - z0, w=2.0, seam=0.9, seed=7)
    L.put(u0, v0, z0, u1, v0 + 0.5, z0 + h, gaps, grain, n=0.06)
    L.put(u0, v1 - 0.5, z0, u1, v1, z0 + h, gaps, grain, n=0.06)
    L.put(u0, v0, z0, u0 + 0.5, v1, z0 + h, gaps, grain, n=0.06)
    L.put(u1 - 0.5, v0, z0, u1, v1, z0 + h, gaps, grain, n=0.06)
    L.box(u0 + 0.5, v0 + 0.5, z0, u1 - 0.5, v1 - 0.5, z0 + 0.5, mul(col, 0.7), n=0.05)


def bottle(L, u, v, z, col, h=5.0, r=0.75, cap=None, label=None, neck=1.8):
    """Glass bottle standing at (u, v, z): body, shoulder, neck, cap, label."""
    L.cyl(u, v, r, z, z + h - neck, col, n=0.04)
    L.cyl(u, v, r * 0.62, z + h - neck - 0.01, z + h - neck + 0.6, col, n=0.03)
    L.cyl(u, v, 0.3, z + h - neck, z + h, mul(col, 1.08), n=0.03)
    if cap is not None:
        L.cyl(u, v, 0.34, z + h - 0.45, z + h + 0.15, cap, n=0)
    if label is not None:
        L.cyl(u, v, r + 0.05, z + 1.0, z + 2.6, label, n=0.03, paint=True)
    # glint on the lit side
    L.box(u - r, v + r * 0.3, z + h * 0.35, u - r + 0.5, v + r, z + h - neck - 0.3, mix(col, GLINT, 0.55),
          n=0, paint=True)


def bottle_row(L, rng, u0, u1, v, z, h=5.0, step=1.5, fill=0.9, cols=BOTTLES, r=0.75):
    u = u0
    while u <= u1:
        if rng.random() < fill:
            hh = h * rng.uniform(0.85, 1.12)
            bottle(L, u, v, z, cols[int(rng.integers(len(cols)))], hh, r,
                   cap=CAPS[int(rng.integers(len(CAPS)))],
                   label=LABELS[int(rng.integers(len(LABELS)))] if rng.random() < 0.8 else None)
        u += step


def chair(m, cx, cy, fwd, col, back_slats=3):
    """Monobloc plastic armchair (seat 0.44 m) centred on (cx, cy), facing fwd."""
    L = Local(m, cx, cy, fwd)
    dk = mul(col, 0.84)
    # legs: broad, splayed
    for su in (-1, 1):
        for sv in (-1, 1):
            L.seg((su * 2.5, sv * 2.3, 6.6), (su * 3.0, sv * 2.8, 0.3), 0.55, dk, n=0.03)
    L.box(-3.0, -2.8, 6.3, 3.0, 2.9, 7.1, col, n=0.03)                          # seat
    L.box(-3.0, 2.3, 6.0, 3.0, 3.0, 6.6, dk, n=0.02)                            # front lip
    # back, leaning back, vertical slats
    def back(U, V, Z):
        vb = -2.3 - 0.16 * (Z - 7.0)
        sh = (V <= vb) & (V > vb - 0.9) & (np.abs(U) < 3.0 - 0.06 * np.maximum(Z - 12.5, 0) ** 2)
        if back_slats:
            w = 6.0 / (2 * back_slats + 1)
            k = np.floor((U + 3.0) / w).astype(int)
            hole = (k % 2 == 1) & (Z > 8.2) & (Z < 12.2)
            sh &= ~hole
        return sh
    L.put(-3.1, -5.0, 7.0, 3.1, -1.5, 14.4, back, col, n=0.03)
    # armrests and their front supports
    for su in (-1, 1):
        L.seg((su * 3.1, -2.6, 10.6), (su * 3.1, 1.6, 10.4), 0.5, col, n=0.02)
        L.seg((su * 3.1, 1.6, 10.4), (su * 2.9, 2.4, 6.8), 0.48, dk, n=0.02)
    return L


def round_table(m, cx, cy, r, col, z=11.4):
    """Round plastic table on a pedestal with a round foot."""
    L = Local(m, cx, cy)
    dk = mul(col, 0.82)
    L.cyl(0, 0, r, z - 0.8, z, col, n=0.03)
    L.ring(0, 0, r - 0.5, r, z - 1.4, z - 0.8, dk, n=0.02)
    L.ring(0, 0, r - 0.6, r, z - 0.01, z + 0.35, mul(col, 1.05), n=0.02)
    L.cyl(0, 0, 0.9, 0.8, z - 0.8, dk, n=0.03)
    L.put(-3.0, -3.0, 0, 3.0, 3.0, 1.2, lambda U, V, Z: U * U + V * V <= (3.0 - Z * 0.9) ** 2, dk, n=0.03)
    return L


def canopy(L, cu, cv, apex, rad, slope, cols, panels=8, scallop=0.8, rot=0.0, thick=0.9):
    """Umbrella canopy: a shallow cone of alternating panels with a
    scalloped valance and thin ribs."""
    cs = np.asarray(cols, float)

    def surf(U, V):
        rr = np.sqrt((U - cu) ** 2 + (V - cv) ** 2)
        return apex - slope * rr, rr

    def fn(U, V, Z):
        top, rr = surf(U, V)
        a = np.arctan2(V - cv, U - cu) + rot
        ph = (a / (2 * np.pi) * panels) % 1.0
        drop = scallop * (0.35 + 0.65 * np.abs(np.sin(ph * np.pi)))
        body = (rr <= rad) & (Z <= top) & (Z > top - thick)
        val = (rr <= rad) & (rr > rad - 0.7) & (Z <= top) & (Z > top - thick - drop)
        return body | val

    def colfn(U, V, Z):
        a = np.arctan2(V - cv, U - cu) + rot
        k = np.floor(((a / (2 * np.pi)) % 1.0) * panels).astype(int) % len(cs)
        c = cs[k].copy()
        ph = ((a / (2 * np.pi)) * panels) % 1.0
        rib = (ph < 0.06) | (ph > 0.94)
        c[rib] *= 0.8
        top = apex - slope * np.sqrt((U - cu) ** 2 + (V - cv) ** 2)
        c[Z < top - thick - 0.05] *= 0.86          # valance a shade darker
        return c
    L.put(cu - rad, cv - rad, apex - slope * rad - thick - scallop - 0.2, cu + rad, cv + rad, apex + 0.1,
          fn, colfn, n=0.025)
    L.ell(cu, cv, apex + 0.3, 0.6, 0.6, 0.6, mix(cols[0], WHITE, 0.4), n=0)


def hip_roof(L, u0, v0, u1, v1, z_eave, z_top, thick, col, z_cap=None):
    """Hip (or pyramid, when square) roof shell over the rectangle: height
    z_eave at the edges rising to z_top (flat ridge when the slope reaches
    z_top before the middle). Returns the height function."""
    half = min(u1 - u0, v1 - v0) / 2.0
    slope = (z_top - z_eave) / half

    def d_edge(U, V):
        return np.minimum(np.minimum(U - u0, u1 - U), np.minimum(V - v0, v1 - V))

    def fn(U, V, Z):
        top = np.minimum(z_eave + slope * d_edge(U, V), z_top)
        return (Z <= top) & (Z > top - thick)
    L.put(u0, v0, z_eave - thick - 0.1, u1, v1, z_top + 0.1, fn, col, n=0.03)
    return d_edge, slope


def face_coord(u0, v0, u1, v1):
    """For a hip roof: coordinate along the eave of the face a cell lies on
    (u on the front/back faces, v on the side faces)."""
    def fn(U, V):
        du = np.minimum(U - u0, u1 - U)
        dv = np.minimum(V - v0, v1 - V)
        return np.where(dv <= du, U, V)
    return fn


def scallop_band(L, u0, u1, v0, v1, z_top, depth, col, period=2.6, axis="u", thick=0.5):
    """Valance with a scalloped lower edge along u (or v)."""
    def fn(U, V, Z):
        s = U if axis == "u" else V
        ph = ((s - (u0 if axis == "u" else v0)) / period) % 1.0
        bottom = z_top - depth * (0.45 + 0.55 * np.sin(ph * np.pi))
        return Z > bottom
    L.put(u0, v0, z_top - depth - 0.1, u1, v1, z_top, fn, col, n=0.03)


def glints(L, u0, u1, v, z0, z1, n=2, w=0.5, col=GLINT):
    """Diagonal highlight streaks on a (transparent) pane at local v."""
    span = u1 - u0
    for k in range(n):
        a = u0 + span * (0.18 + 0.42 * k)
        L.put(u0, v - 0.5, z0, u1, v, z1,
              lambda U, V, Z, a=a: np.abs((U - a) - (Z - z0) * 0.55) < w, col, n=0)


def pane_frame(L, u0, u1, v0, v1, z0, z1, col, t=0.5):
    """Thin frame (edges only) of a box: glass panes left open."""
    for (a, b) in ((u0, v0), (u1 - t, v0), (u0, v1 - t), (u1 - t, v1 - t)):
        L.box(a, b, z0, a + t, b + t, z1, col, n=0.02)
    for z in (z0, z1 - t):
        L.box(u0, v0, z, u1, v0 + t, z + t, col, n=0.02)
        L.box(u0, v1 - t, z, u1, v1, z + t, col, n=0.02)
        L.box(u0, v0, z, u0 + t, v1, z + t, col, n=0.02)
        L.box(u1 - t, v0, z, u1, v1, z + t, col, n=0.02)


def wheel(L, cu, cv, cz, r, w, axis="v", hub=STEEL):
    """Tyre with a hub; axle along local v (default) or u."""
    if axis == "v":
        L.cylv(cu, cz, r, cv - w / 2, cv + w / 2, TYRE, n=0.03)
        L.cylv(cu, cz, r * 0.5, cv - w / 2 - 0.1, cv + w / 2 + 0.1, hub, n=0.02)
    else:
        L.cylu(cv, cz, r, cu - w / 2, cu + w / 2, TYRE, n=0.03)
        L.cylu(cv, cz, r * 0.5, cu - w / 2 - 0.1, cu + w / 2 + 0.1, hub, n=0.02)


# ======================================================================================
# BEACH
# ======================================================================================
ROOF_RED = C((238, 78, 54), 1.0, 1.0)
SAND = C((212, 186, 136))


@prop9("quiosque_praia", foot=(2, 2), h=60)
def quiosque_praia(m, r):
    """Beach kiosk: red pyramid roof on wooden posts, a counter on every side
    with bottles behind it, and the QUIOSQUE sign hanging at the front."""
    L = Local(m)
    rng = np.random.default_rng(911)
    L.box(2, 2, 0, 30, 30, 0.7, WOOD_D, n=0.05)                                   # deck
    for (a, b) in ((2, 2), (28.4, 2), (2, 28.4), (28.4, 28.4), (15.2, 28.4), (28.4, 15.2)):
        L.box(a, b, 0, a + 1.6, b + 1.6, 38.6, planks(WOOD_M, lambda U, V, Z: Z, w=40, seed=3), n=0.05)
    # counters on the four sides: vertical boards, a top that overhangs
    vb = planks(WOOD_L, lambda U, V, Z: U + V, w=2.0, seed=11)
    L.box(2, 28.4, 0, 30, 30, 15.4, vb)                                           # front
    L.box(28.4, 2, 0, 30, 30, 15.4, vb)                                           # right
    L.box(2, 2, 0, 30, 3.6, 15.4, vb)                                             # back
    L.box(2, 2, 0, 3.6, 30, 15.4, vb)                                             # left
    L.box(2, 28.3, 7.2, 30, 30.2, 8.0, WOOD_D, n=0.03, paint=True)                # rails
    L.box(28.3, 2, 7.2, 30.2, 30, 8.0, WOOD_D, n=0.03, paint=True)
    top = planks(mix(WOOD_L, CREAM, 0.15), lambda U, V, Z: U * 0.0 + V, w=3.0, seed=5)
    for (a0, b0, a1, b1) in ((1.2, 27.4, 30.8, 30.8), (27.4, 1.2, 30.8, 30.8), (1.2, 1.2, 30.8, 4.6),
                             (1.2, 1.2, 4.6, 30.8)):
        L.box(a0, b0, 15.4, a1, b1, 16.6, top)
    # grey cool-box doors in the front counter (as drawn)
    for a in (5.0, 9.6):
        L.box(a, 30.0, 2.0, a + 4.0, 30.5, 13.0, STEEL_D, n=0.04)
        L.box(a + 0.4, 30.0, 2.4, a + 3.6, 30.6, 12.6, STEEL, n=0.04)
        L.box(a + 3.0, 30.5, 9.0, a + 3.5, 31.0, 11.0, CHROME, n=0)
    # inner ledges with bottles behind each counter
    for side in range(4):
        if side == 0:
            L.box(4, 25.4, 0, 28, 28.4, 13.0, WOOD_D, n=0.04)
            bottle_row(L, rng, 4.8, 27.2, 26.9, 13.0, h=5.4, step=1.5)
        elif side == 1:
            L.box(25.4, 4, 0, 28.4, 25, 13.0, WOOD_D, n=0.04)
            Lr = Local(m, 26.9, 16, (1, 0))
            bottle_row(Lr, rng, -11.2, 11.2, 0, 13.0, h=5.4, step=1.5)
        elif side == 2:
            L.box(4, 3.6, 0, 28, 6.6, 13.0, WOOD_D, n=0.04)
            bottle_row(L, rng, 4.8, 27.2, 5.1, 13.0, h=5.4, step=1.6, fill=0.7)
        else:
            L.box(3.6, 4, 0, 6.6, 28, 13.0, WOOD_D, n=0.04)
            Ll = Local(m, 5.1, 16, (-1, 0))
            bottle_row(Ll, rng, -11.2, 11.2, 0, 13.0, h=5.4, step=1.6, fill=0.7)
    # central rack with two shelves of bottles
    L.box(11, 11, 0, 21, 21, 12, WOOD_D, n=0.05)
    L.box(10.5, 10.5, 20, 21.5, 21.5, 20.8, WOOD_M, n=0.04)
    for z in (12, 20.8):
        for vv in (12.6, 16.0, 19.4):
            bottle_row(L, rng, 12.25, 20.0, vv, z, h=5.0, step=1.5, fill=0.75)
    for (a, b) in ((11, 11), (20.4, 11), (11, 20.4), (20.4, 20.4)):
        L.box(a, b, 12, a + 0.6, b + 0.6, 20.8, WOOD_D, n=0.03)
    # roof: red pyramid with seams, lighter hips, a fascia band and a finial
    u0, v0, u1, v1 = 0.0, 0.0, 32.0, 32.0
    along = face_coord(u0, v0, u1, v1)

    def roof_col(U, V, Z):
        c = np.broadcast_to(np.asarray(ROOF_RED, float), (len(U), 3)).copy()
        s = along(U, V)
        c[(s % 3.4) < 0.6] *= 0.8
        hip = np.abs(np.abs(U - 16) - np.abs(V - 16)) < 0.55
        c[hip] = np.asarray(mix(ROOF_RED, WHITE, 0.45))
        return c
    hip_roof(L, u0, v0, u1, v1, 38.6, 55.0, 1.3, roof_col)
    rim = lambda U, V, Z: np.minimum(np.minimum(U - u0, u1 - U), np.minimum(V - v0, v1 - V)) < 0.6
    L.put(u0, v0, 36.6, u1, v1, 38.7, rim, RED_D, n=0.03)
    L.put(u0, v0, 36.6, u1, v1, 37.1, rim, mix(RED_D, WHITE, 0.5), n=0.02)
    L.cyl(16, 16, 0.7, 54, 57, WOOD_D, n=0.02)
    # QUIOSQUE sign board on the front edge, standing up in front of the eave
    L.box(1.6, 30.6, 33.0, 30.4, 31.8, 42.6, DARK, n=0.02)
    L.box(2.1, 30.5, 33.5, 29.9, 31.9, 42.1, C((246, 236, 214), 1.0, 1.0), n=0.03)
    paint_text(L, "QUIOSQUE", 16.0, 32.0, 40.6, C((40, 32, 28), 1.0, 1.0), font=FONT_L)
    m.stain(SAND, 0.45, 0.3, 0.6, 0.78, zmax=4, seed=2)
    wear(m, 0.14, 10, 0.08)


THATCH = C((238, 176, 84), 1.0, 1.0)


def thatch_roof(L, m, u0, v0, u1, v1, z_eave, z_top, seed=3):
    """Straw roof: thick pyramid shell, downslope streaks, tier lines and a
    ragged fringe below the eave."""
    along = face_coord(u0, v0, u1, v1)
    half = min(u1 - u0, v1 - v0) / 2.0
    slope = (z_top - z_eave) / half
    base = np.asarray(THATCH, float)

    def d_edge(U, V):
        return np.minimum(np.minimum(U - u0, u1 - U), np.minimum(V - v0, v1 - V))

    def fn(U, V, Z):
        d = d_edge(U, V)
        top = np.minimum(z_eave + slope * d, z_top)
        s = along(U, V)
        fringe = 0.6 + 1.6 * ihash(np.floor(s * 2).astype(np.int64), seed=seed)
        lo = np.where(d < 1.6, top - 1.8 - fringe, top - 1.8)
        return (Z <= top) & (Z > lo)

    def col(U, V, Z):
        s = along(U, V)
        d = d_edge(U, V)
        st = ihash(np.floor(s * 2).astype(np.int64), np.floor(d / 3.0).astype(np.int64), seed=seed + 1)
        c = base[None] * (0.7 + 0.42 * st)[:, None]
        tier = ((d % 3.0) < 0.55) & (d > 1.0)
        c[tier] *= 0.72
        c[d < 0.9] *= 0.85
        return c
    L.put(u0, v0, z_eave - 4.2, u1, v1, z_top + 0.1, fn, col, n=0.06)
    cu, cv = (u0 + u1) / 2, (v0 + v1) / 2
    L.put(cu - 1.6, cv - 1.6, z_top - 0.5, cu + 1.6, cv + 1.6, z_top + 2.6,
          lambda U, V, Z: (U - cu) ** 2 + (V - cv) ** 2 <= (1.6 - (Z - z_top) * 0.5) ** 2,
          mul(THATCH, 0.8), n=0.08)


def stool(m, cx, cy, seat=C((240, 190, 46)), wood=WOOD_M, hgt=11.2):
    """Bar stool: four splayed wooden legs, a footrest and a round padded seat."""
    L = Local(m, cx, cy)
    for su in (-1, 1):
        for sv in (-1, 1):
            L.seg((su * 1.2, sv * 1.2, hgt - 0.8), (su * 1.9, sv * 1.9, 0.3), 0.42, wood, n=0.04)
    for (a, b, c, d) in ((-1.7, -1.7, 1.7, -1.3), (-1.7, 1.3, 1.7, 1.7), (-1.7, -1.7, -1.3, 1.7),
                         (1.3, -1.7, 1.7, 1.7)):
        L.box(a, b, 4.0, c, d, 4.6, mul(wood, 0.85), n=0.03)
    L.cyl(0, 0, 2.1, hgt - 1.4, hgt - 0.7, mul(wood, 0.8), n=0.03)
    L.put(-2.2, -2.2, hgt - 0.8, 2.2, 2.2, hgt + 0.4,
          lambda U, V, Z: U * U + V * V <= (2.2 - np.maximum(Z - (hgt - 0.1), 0) * 0.8) ** 2, seat, n=0.04)


@prop9("quiosque_sape", foot=(2, 2), h=60)
def quiosque_sape(m, r):
    """Thatched beach kiosk: straw roof on four round posts, a plank counter
    on every side with bottles and a cool box, and four yellow-topped stools
    along the front and right side."""
    L = Local(m)
    rng = np.random.default_rng(927)
    for (a, b) in ((3.6, 3.6), (23.4, 3.6), (3.6, 23.4), (23.4, 23.4)):
        L.cyl(a, b, 1.05, 0, 37.5, WOOD_D, n=0.05)
    vb = planks(C((150, 84, 36)), lambda U, V, Z: U + V, w=1.8, seed=21, lo=0.78, hi=1.12)
    bx0, bx1 = 2.6, 24.4
    L.box(bx0, bx1 - 1.4, 0, bx1, bx1, 15.0, vb)                                   # front
    L.box(bx1 - 1.4, bx0, 0, bx1, bx1, 15.0, vb)                                   # right
    L.box(bx0, bx0, 0, bx1, bx0 + 1.4, 15.0, vb)                                   # back
    L.box(bx0, bx0, 0, bx0 + 1.4, bx1, 15.0, vb)                                   # left
    top = planks(WOOD_L, lambda U, V, Z: U, w=4.0, seed=6)
    for (a0, b0, a1, b1) in ((2.0, 22.2, 25.0, 25.0), (22.2, 2.0, 25.0, 25.0), (2.0, 2.0, 25.0, 4.8),
                             (2.0, 2.0, 4.8, 25.0)):
        L.box(a0, b0, 15.0, a1, b1, 16.2, top)
    L.box(4.0, 4.0, 0, 23.0, 23.0, 0.6, WOOD_D, n=0.05)
    # shelves inside, bottles in rows
    L.box(4.0, 19.6, 0, 23.0, 22.6, 12.6, WOOD_D, n=0.05)
    bottle_row(L, rng, 4.75, 21.75, 21.1, 12.6, h=5.6, step=1.5)
    L.box(19.6, 4.0, 0, 22.6, 19.6, 12.6, WOOD_D, n=0.05)
    bottle_row(Local(m, 21.1, 12.0, (1, 0)), rng, -7.25, 7.25, 0, 12.6, h=5.6, step=1.5)
    L.box(4.0, 4.0, 0, 19.6, 7.0, 21.0, WOOD_M, n=0.05)
    L.box(4.0, 7.0, 13.0, 19.6, 9.2, 13.6, WOOD_D, n=0.03)
    bottle_row(L, rng, 4.75, 18.75, 8.1, 13.6, h=5.4, step=1.5, fill=0.85)
    L.box(4.0, 7.0, 20.4, 19.6, 9.2, 21.0, WOOD_D, n=0.03)
    # glass-front cool box on the counter, as drawn
    L.box(9.0, 21.6, 16.2, 16.0, 24.6, 19.6, C((150, 196, 214)), n=0.03)
    L.box(9.0, 21.6, 19.6, 16.0, 24.6, 20.2, WHITE, n=0.02)
    L.box(9.6, 24.5, 16.8, 15.4, 24.7, 19.0, mix(C((150, 196, 214)), WHITE, 0.4), n=0, paint=True)
    # straw roof
    thatch_roof(L, m, 0.0, 0.0, 27.0, 27.0, 36.5, 55.0)
    # four stools along the front and the right side
    for a in (8.5, 18.5):
        stool(m, a, 28.6)
        stool(m, 28.6, a)
    m.stain(SAND, 0.4, 0.3, 0.6, 0.78, zmax=4, seed=2)
    wear(m, 0.14, 10, 0.08)


@prop9("guarda_sol_mesa", rot=1, h=40, pad=5)
def guarda_sol_mesa(m, r):
    """Red and white beach umbrella over a round yellow plastic table with
    two plastic armchairs."""
    # brighter yellow: the canopy's shadow darkens everything under it
    sun = C((255, 214, 44), 1.0, 1.0)
    chair(m, 3.0, 8.0, (1, 0), sun)
    chair(m, 13.0, 8.0, (-1, 0), sun)
    round_table(m, 8.0, 8.0, 4.6, sun, z=11.6)
    L = Local(m)
    L.cyl(8.0, 8.0, 0.45, 0, 35.6, C((222, 220, 214)), n=0.02)
    canopy(L, 8.0, 8.0, 35.8, 12.6, 0.42, [RED, WHITE], panels=8, rot=0.2)
    wear(m, 0.1, 6, 0.06)


@prop9("guarda_sol", rot=1, h=38, pad=6)
def guarda_sol(m, r):
    """A lone beach umbrella stuck in a mound of sand: orange, white and
    red-orange panels on a slightly leaning pole."""
    L = Local(m)
    L.put(3.0, 3.0, 0, 13.0, 13.0, 1.6,
          lambda U, V, Z: ((U - 8) / 4.6) ** 2 + ((V - 8) / 4.0) ** 2 + (Z / 1.5) ** 2 <= 1, SAND, n=0.08)
    L.seg((8.0, 8.0, 0.0), (9.2, 7.6, 33.6), 0.45, C((226, 222, 212)), n=0.02)
    canopy(L, 9.2, 7.6, 34.0, 12.0, 0.45,
           [C((242, 112, 22)), C((246, 230, 192)), C((228, 62, 24)), C((246, 230, 192))], panels=8, rot=0.35)
    wear(m, 0.08, 4, 0.05)


@prop9("espreguicadeira", foot=(1, 2), h=18)
def espreguicadeira(m, r):
    """Beach lounger: white plastic frame and legs, blue-and-white striped
    fabric, back rest raised at the back end (-y)."""
    L = Local(m)
    fr = C((226, 224, 216))
    for x in (3.0, 12.2):
        L.box(x, 3.0, 4.4, x + 0.8, 30.0, 5.4, fr, n=0.02)                        # side rails
        for y in (3.4, 18.0, 28.6):
            L.box(x, y, 0, x + 0.8, y + 0.9, 4.6, mul(fr, 0.9), n=0.02)           # legs
    L.box(3.0, 29.2, 4.4, 13.0, 30.0, 5.4, fr, n=0.02)
    fab = stripes([WHITE, BLUE_S, BLUE_S, WHITE, WHITE, BLUE_S, BLUE_S, WHITE], lambda U, V, Z: U - 3.8, 1.05)
    L.box(3.8, 12.0, 4.8, 12.2, 29.2, 5.8, fab, n=0.03)                             # seat
    # back rest: a slab rising from y 12 (z 5.8) to y 3 (z 15)
    def rest(U, V, Z):
        zt = 5.8 + (12.0 - V) * 1.02
        return (Z <= zt + 0.5) & (Z > zt - 0.6)
    L.put(3.8, 3.0, 4.8, 12.2, 12.4, 16.0, rest, fab, n=0.03)
    L.put(3.0, 3.0, 4.8, 3.8, 12.4, 16.0, rest, fr, n=0.02)
    L.put(12.2, 3.0, 4.8, 13.0, 12.4, 16.0, rest, fr, n=0.02)
    L.seg((3.4, 6.2, 5.0), (3.4, 4.6, 11.0), 0.4, fr)                              # prop bars
    L.seg((12.6, 6.2, 5.0), (12.6, 4.6, 11.0), 0.4, fr)
    wear(m, 0.08, 4, 0.05)


def surfboard(L, cu, cv, z0, length, width, base, rail=None, stripe=None, lean=0.0):
    """Upright surfboard, deck facing +v: rounded tail, pointed nose."""
    def outline(U, V, Z):
        t = (Z - z0) / length
        tt = np.clip(t, 0, 1)
        hw = np.where(tt < 0.42, np.sqrt(np.clip(1 - ((0.42 - tt) / 0.46) ** 2, 0, 1)),
                      np.sqrt(np.clip(1 - np.clip((tt - 0.42) / 0.58, 0, 1) ** 1.6, 0, 1)))
        hw = width / 2 * hw
        vc = cv - lean * (Z - z0)
        return (np.abs(U - cu) <= hw) & (np.abs(V - vc) < 0.65) & (t >= 0) & (t <= 1)

    def col(U, V, Z):
        c = np.broadcast_to(np.asarray(base, float), (len(U), 3)).copy()
        t = np.clip((Z - z0) / length, 0, 1)
        hw = np.where(t < 0.42, np.sqrt(np.clip(1 - ((0.42 - t) / 0.46) ** 2, 0, 1)),
                      np.sqrt(np.clip(1 - np.clip((t - 0.42) / 0.58, 0, 1) ** 1.6, 0, 1))) * width / 2
        if rail is not None:
            c[np.abs(U - cu) > hw - 1.1] = np.asarray(rail, float)
        if stripe is not None:
            c[np.abs(U - cu) < 0.5] = np.asarray(stripe, float)
        return c
    L.put(cu - width / 2 - 0.1, cv - lean * length - 1, z0, cu + width / 2 + 0.1, cv + 1, z0 + length + 0.1,
          outline, col, n=0.02)


@prop9("pranchas_surf", h=34)
def pranchas_surf(m, r):
    """Two surfboards standing on their tails in the sand: a yellow one with
    an orange stringer and a white one with red rails."""
    L = Local(m)
    L.put(1.0, 4.0, 0, 15.0, 12.0, 1.4,
          lambda U, V, Z: ((U - 8) / 7.0) ** 2 + ((V - 8) / 3.6) ** 2 + (Z / 1.3) ** 2 <= 1, SAND, n=0.08)
    surfboard(L, 11.2, 6.6, 0.4, 31.0, 7.0, WHITE, rail=RED, lean=0.05)
    surfboard(L, 5.0, 9.4, 0.2, 29.0, 7.0, C((242, 194, 28)), stripe=C((214, 110, 26)), lean=0.04)
    wear(m, 0.06, 3, 0.04)


@prop9("rede_volei", foot=(1, 3), h=42)
def rede_volei(m, r):
    """Beach volleyball net between two banded wooden posts (net along y)."""
    L = Local(m)
    post = C((206, 120, 42))
    for y in (2.0, 46.0):
        L.cyl(8.0, y, 0.95, 0, 38.5, post, n=0.04)
        for z in (11.0, 24.0, 35.0):
            L.cyl(8.0, y, 1.05, z, z + 0.9, C((96, 52, 22)), n=0.02)
        L.ell(8.0, y, 38.6, 0.95, 0.95, 0.6, mul(post, 0.9), n=0)
        L.put(5.0, y - 3, 0, 11.0, y + 3, 1.0,
              lambda U, V, Z, y=y: ((U - 8) / 2.8) ** 2 + ((V - y) / 2.6) ** 2 + (Z / 0.9) ** 2 <= 1, SAND, n=0.08)
    net = C((228, 228, 222))

    def mesh(U, V, Z):
        a = (np.floor((V - 3.0) * 2).astype(int) % 3 == 0)
        b = (np.floor((Z - 24.5) * 2).astype(int) % 3 == 0)
        return a | b
    L.put(7.5, 2.9, 24.5, 8.0, 45.1, 35.2, mesh, mul(net, 0.9), n=0.03)
    L.box(7.5, 2.9, 35.0, 8.5, 45.1, 36.6, net, n=0.02)                              # top band
    L.box(7.5, 2.9, 24.0, 8.0, 45.1, 24.5, net, n=0.02)                              # bottom cord
    for y in (2.9, 44.6):
        L.box(7.5, y, 24.0, 8.0, y + 0.5, 36.6, net, n=0.02)
    wear(m, 0.08, 4, 0.05)


# ---- palms -----------------------------------------------------------------------------
FROND = [C((104, 156, 16), 0.97, 0.98), C((146, 192, 22), 0.97, 0.98), C((78, 122, 10), 0.97, 0.98),
         C((124, 172, 20), 0.97, 0.98)]
RACHIS = C((150, 160, 70))
TRUNK = C((224, 148, 72))
TRUNK_D = C((140, 80, 36))


def frond(L, rng, base, az, elev, length, droop, leaf, cols=FROND, rach=RACHIS, gap=1.35, dead=False,
          hang=(0.5, 0.75)):
    """One pinnate palm frond: a rachis that rises at `elev` and droops
    (z falls by droop * length * s^2), with thin leaflets hanging from both
    sides every `gap` voxels, longest a third of the way out."""
    base = np.asarray(base, float)
    ca, sa = np.cos(az), np.sin(az)
    d0 = np.array([ca * np.cos(elev), sa * np.cos(elev), np.sin(elev)])
    side = np.array([-sa, ca, 0.0])

    def at(s):
        return base + d0 * length * s + np.array([0, 0, -droop * length * s * s])

    def tangent(s):
        t = d0 * length + np.array([0, 0, -2 * droop * length * s])
        return t / np.linalg.norm(t)
    steps = 12
    pts = [at(i / steps) for i in range(steps + 1)]
    for i, (a, b) in enumerate(zip(pts[:-1], pts[1:])):
        L.seg(a, b, 0.5 - 0.22 * i / steps, rach, n=0.03, mat=2)
    n = max(4, int(length / gap))
    for i in range(1, n):
        s = (i + rng.uniform(-0.2, 0.2)) / n
        p = at(s)
        tg = tangent(s)
        ll = leaf * (0.35 + 0.65 * min(1.0, s * 3.0)) * (1.0 - s) ** 0.5
        if ll < 0.8:
            continue
        for sg in (-1, 1):
            hg = rng.uniform(*hang)
            dv = side * sg * (1.0 - hg * 0.5) + np.array([0, 0, -hg]) + tg * 0.55
            dv /= np.linalg.norm(dv)
            col = cols[int(rng.integers(len(cols)))]
            if dead:
                col = mix(col, C((150, 112, 60)), 0.85)
            tip = p + dv * ll
            mid = p + dv * ll * 0.5
            L.seg(p, mid, 0.42, mul(col, 0.9), n=0.04, mat=2)
            L.seg(mid, tip, 0.34, mix(col, C((190, 200, 70)), 0.25 if not dead else 0.0), n=0.05, mat=2)


def palm_trunk(L, pts, r0, r1, phase=0.0):
    """Ringed palm trunk through the points, tapering r0 -> r1."""
    def col(U, V, Z):
        k = ((Z + phase) % 2.3) < 0.62
        c = np.where(k[:, None], np.asarray(TRUNK_D, float)[None], np.asarray(TRUNK, float)[None])
        return c * (0.92 + 0.12 * ihash(np.floor(Z / 2.3).astype(np.int64), seed=5))[:, None]
    n = len(pts) - 1
    for i, (a, b) in enumerate(zip(pts[:-1], pts[1:])):
        ra = r0 + (r1 - r0) * i / n
        rb = r0 + (r1 - r0) * (i + 1) / n
        L.seg(a, b, ra, col, r1=rb, n=0.04)


def bezier(p0, p1, p2, n):
    p0, p1, p2 = (np.asarray(p, float) for p in (p0, p1, p2))
    return [(1 - t) ** 2 * p0 + 2 * (1 - t) * t * p1 + t * t * p2 for t in np.linspace(0, 1, n + 1)]


@prop9("tree_coqueiro", rot=1, h=100, pad=38)
def tree_coqueiro(m, r):
    """Coconut palm as drawn: a stout ringed trunk curving up from a flared
    base, a wide crown of long arching fronds and a cluster of coconuts
    showing under it (plus one dead frond)."""
    L = Local(m)
    rng = np.random.default_rng(941)
    top = np.array([3.5, 10.0, 84.0])
    pts = bezier((8.0, 8.0, 0.0), (9.5, 7.0, 46.0), top, 12)
    palm_trunk(L, pts, 3.0, 1.9)
    for k in range(7):                                                         # root flare
        a = k / 7 * 2 * np.pi + 0.3
        L.seg((8.0, 8.0, 3.6), (8 + np.cos(a) * 4.4, 8 + np.sin(a) * 4.4, 0.2), 1.5, TRUNK_D, r1=0.7, n=0.05)
    L.ell(top[0], top[1], top[2] - 0.5, 2.9, 2.9, 2.8, C((120, 104, 52)), n=0.06)     # crown shaft
    nf = 11
    for k in range(nf):
        az = k / nf * 2 * np.pi + rng.uniform(-0.12, 0.12) + 0.5
        if k % 4 == 1:
            elev, droop, ln = rng.uniform(1.1, 1.25), 0.75, rng.uniform(24, 28)      # young, upright
        elif k % 4 == 3:
            elev, droop, ln = rng.uniform(0.4, 0.55), 1.1, rng.uniform(30, 33)       # old, hanging
        else:
            elev, droop, ln = rng.uniform(0.78, 0.92), 1.15, rng.uniform(35, 38)     # arching
        frond(L, rng, top + np.array([0, 0, 0.8]), az, elev, ln, droop, rng.uniform(8.0, 9.0),
              hang=(0.38, 0.6))
    frond(L, rng, top + np.array([0, 0, -1.2]), 2.3, -0.5, 18, 0.25, 4.5, dead=True,
          rach=C((140, 104, 56)), hang=(0.8, 0.95))
    nuts = [(3.0, 3.0, -5.0), (4.3, 1.2, -4.4), (1.2, 4.3, -4.4), (3.4, 3.4, -8.2), (1.6, 4.6, -7.6),
            (4.6, 1.6, -7.6), (4.4, -1.8, -5.0), (-1.8, 4.4, -5.0), (-2.6, -2.6, -4.2)]
    for k, (du, dv, dz) in enumerate(nuts):                                    # coconut cluster
        L.ell(top[0] + du, top[1] + dv, top[2] + dz, 1.9, 1.9, 2.1,
              C((150, 104, 44), 1.0, 1.0) if k % 3 else C((176, 150, 60)), n=0.06)
    wear(m, 0.12, 8, 0.05)


@prop9("tree_coqueiro_jovem", rot=1, h=44, pad=18)
def tree_coqueiro_jovem(m, r):
    """Young coconut palm: a stout bulbous trunk with leaf scars and a
    fountain of arching fronds."""
    L = Local(m)
    rng = np.random.default_rng(947)

    def scar(U, V, Z):
        a = np.arctan2(V - 8, U - 8)
        k = ihash(np.floor(a * 2.5 + Z * 0.4).astype(np.int64), np.floor(Z / 1.6).astype(np.int64), seed=3)
        c = np.asarray(TRUNK, float)[None] * (0.7 + 0.38 * k)[:, None]
        c[((Z % 1.6) < 0.45)] *= 0.78
        return c
    L.put(4.0, 4.0, 0, 12.0, 12.0, 10.0,
          lambda U, V, Z: (U - 8) ** 2 + (V - 8) ** 2 <= (3.0 - Z * 0.1 - 0.9 * np.maximum(Z - 6, 0) / 4) ** 2,
          scar, n=0.04)
    top = np.array([8.0, 8.0, 10.5])
    L.ell(8, 8, 10.0, 2.2, 2.2, 2.0, C((120, 112, 52)), n=0.05)
    nf = 10
    for k in range(nf):
        az = k / nf * 2 * np.pi + rng.uniform(-0.2, 0.2) + 0.25
        if k % 3 == 0:
            elev, droop = rng.uniform(1.2, 1.4), 0.45
        else:
            elev, droop = rng.uniform(0.8, 1.05), 0.85
        frond(L, rng, top, az, elev, rng.uniform(15, 19), droop, rng.uniform(4.8, 5.8), gap=1.2)
    L.put(3.0, 3.0, 0, 13.0, 13.0, 1.2,
          lambda U, V, Z: ((U - 8) / 5.0) ** 2 + ((V - 8) / 5.0) ** 2 + (Z / 1.1) ** 2 <= 1, SAND, n=0.08)
    wear(m, 0.1, 5, 0.05)


# ---- lifeguard post, shower, cool box --------------------------------------------------
TOWER_RED = C((232, 66, 38), 0.95, 0.98)


@prop9("posto_salva_vidas", foot=(2, 2), h=78)
def posto_salva_vidas(m, r):
    """Red lifeguard tower: four tall posts braced with rails and
    diagonals, a platform with a slatted railing, the posts carrying a
    steep red pyramid roof, a lifebuoy hung on the right side and a ladder
    at the back."""
    L = Local(m)
    wood = planks(TOWER_RED, lambda U, V, Z: Z, w=40, seed=2)
    a0, a1 = 7.0, 23.4                     # post positions (1.6 thick)
    for a in (a0, a1):
        for b in (a0, a1):
            L.box(a, b, 0, a + 1.6, b + 1.6, 57.6, wood, n=0.05)
    rail = mul(TOWER_RED, 0.86)
    for z in (8.0, 19.0):
        L.box(a0, a0, z, a1 + 1.6, a0 + 1.6, z + 1.2, rail, n=0.04)
        L.box(a0, a1, z, a1 + 1.6, a1 + 1.6, z + 1.2, rail, n=0.04)
        L.box(a0, a0, z, a0 + 1.6, a1 + 1.6, z + 1.2, rail, n=0.04)
        L.box(a1, a0, z, a1 + 1.6, a1 + 1.6, z + 1.2, rail, n=0.04)
    for (z0, z1) in ((0.6, 8.0), (9.2, 19.0), (20.2, 29.6)):                     # diagonals
        L.seg((a0 + 1.6, a1 + 0.8, z0), (a1, a1 + 0.8, z1), 0.45, rail, n=0.03)
        L.seg((a1 + 0.8, a1, z0), (a1 + 0.8, a0 + 1.6, z1), 0.45, rail, n=0.03)
        L.seg((a0 + 1.6, a0 + 0.8, z0), (a1, a0 + 0.8, z1), 0.45, rail, n=0.03)
        L.seg((a0 + 0.8, a1, z0), (a0 + 0.8, a0 + 1.6, z1), 0.45, rail, n=0.03)
    # platform and slatted railing
    p0, p1 = 5.6, 26.4
    L.box(p0, p0, 29.6, p1, p1, 31.0, C((150, 70, 40)), n=0.05)
    slats = lambda U, V, Z: ((Z - 31.0) % 2.2) < 1.7
    cab = planks(TOWER_RED, lambda U, V, Z: Z - 31.0, w=2.2, seam=0.75, seed=9)
    for (u0, v0, u1, v1) in ((p0, p1 - 1.2, p1, p1), (p0, p0, p1, p0 + 1.2), (p0, p0, p0 + 1.2, p1),
                             (p1 - 1.2, p0, p1, p1)):
        L.put(u0, v0, 31.0, u1, v1, 38.4, slats, cab, n=0.04)
    for (u0, v0, u1, v1) in ((p0 - 0.4, p1 - 1.6, p1 + 0.4, p1 + 0.4), (p0 - 0.4, p0 - 0.4, p1 + 0.4, p0 + 1.6),
                             (p0 - 0.4, p0 - 0.4, p0 + 1.6, p1 + 0.4), (p1 - 1.6, p0 - 0.4, p1 + 0.4, p1 + 0.4)):
        L.box(u0, v0, 38.4, u1, v1, 39.6, mul(TOWER_RED, 0.8), n=0.04)          # top rail
    L.cut(12.4, p0 - 0.5, 31.1, 19.6, p0 + 1.7, 39.7)                             # gap for the ladder
    # steep pyramid roof on the posts
    u0, v0, u1, v1 = 3.0, 3.0, 29.0, 29.0
    along = face_coord(u0, v0, u1, v1)

    def roof_col(U, V, Z):
        c = np.broadcast_to(np.asarray(C((236, 70, 42), 1.0, 1.0), float), (len(U), 3)).copy()
        c[(along(U, V) % 3.0) < 0.5] *= 0.84
        c[np.abs(np.abs(U - 16) - np.abs(V - 16)) < 0.55] *= 1.15
        return c
    hip_roof(L, u0, v0, u1, v1, 57.0, 74.0, 1.3, roof_col)
    rim = lambda U, V, Z: np.minimum(np.minimum(U - u0, u1 - U), np.minimum(V - v0, v1 - V)) < 0.6
    L.put(u0, v0, 55.6, u1, v1, 57.1, rim, mul(TOWER_RED, 0.75), n=0.03)
    L.cyl(16, 16, 0.6, 73.5, 76.5, DARK, n=0)
    # lifebuoy hung on the right side of the railing
    Lb = Local(m, p1 + 0.6, 17.0, (1, 0))
    zc = 34.0

    def torus(U, V, Z):
        d = np.sqrt(U ** 2 + (Z - zc) ** 2)
        return (d - 3.8) ** 2 + V ** 2 <= 1.3 ** 2

    def buoy(U, V, Z):
        a = np.arctan2(Z - zc, U)
        k = np.floor((a / (2 * np.pi)) * 8 + 0.5).astype(int) % 2
        return np.where(k[:, None] == 0, np.asarray(C((236, 56, 36), 1.0, 1.0), float)[None],
                        np.asarray(C((255, 255, 252), 1.0, 1.0), float)[None])
    Lb.put(-5.3, -1.4, 28.6, 5.3, 1.4, 39.4, torus, buoy, n=0.03)
    Lb.box(-0.3, -1.6, 38.6, 0.3, -0.6, 40.2, DARK, n=0)
    # ladder at the back
    for a in (12.6, 18.8):
        L.box(a, 3.2, 0, a + 0.8, 4.0, 39.6, mul(TOWER_RED, 0.8), n=0.03)
    z = 3.0
    while z < 39:
        L.box(12.6, 3.2, z, 19.6, 4.0, z + 0.6, mul(TOWER_RED, 0.9), n=0.03)
        z += 3.4
    m.stain(SAND, 0.4, 0.3, 0.6, 0.78, zmax=5, seed=3)
    wear(m, 0.14, 12, 0.08)


@prop9("chuveiro_praia", h=40)
def chuveiro_praia(m, r):
    """Beach shower: a painted steel column on a slatted wooden platform,
    a push valve and a shower head on an arm over the front."""
    L = Local(m)
    L.box(2.5, 2.5, 0, 13.5, 13.5, 0.8, C((168, 164, 154)), n=0.05)                # concrete pad
    deck = planks(C((150, 112, 72)), lambda U, V, Z: V, w=1.6, seam=0.45, seed=4)
    L.put(3.0, 3.0, 0.8, 13.0, 13.0, 1.6, lambda U, V, Z: ((V - 3.0) % 1.6) > 0.5, deck, n=0.05)
    L.box(7.0, 3.5, 0, 9.0, 5.5, 2.4, C((140, 138, 132)), n=0.04)                  # footing
    pole = C((70, 132, 178))
    L.cyl(8.0, 4.5, 0.85, 1.6, 36.8, pole, n=0.03)
    for z in (6.0, 18.0, 30.0):
        L.cyl(8.0, 4.5, 0.95, z, z + 1.2, WHITE, n=0.02)                          # painted bands
    L.cylv(8.0, 36.2, 0.55, 4.5, 11.6, CHROME, n=0.02)                            # arm
    L.ell(8.0, 11.2, 35.2, 1.7, 1.7, 0.7, CHROME, n=0.02)                         # head
    L.cyl(8.0, 11.2, 1.3, 34.4, 34.8, STEEL_D, n=0)
    L.cylv(8.0, 18.6, 0.5, 5.2, 6.4, CHROME, n=0)                                  # push valve
    L.cylv(8.0, 18.6, 0.75, 6.2, 6.7, C((200, 50, 40)), n=0)
    m.stain(C((90, 110, 100)), 0.35, 0.35, 0.6, 0.78, zmax=3, seed=6)
    wear(m, 0.12, 6, 0.06)


@prop9("isopor", rot=1, h=12)
def isopor(m, r):
    """White polystyrene cool box with its lid on, a blue strap and a can
    left on the sand beside it."""
    L = Local(m)
    foam = C((236, 234, 226))

    def speck(U, V, Z):
        k = ihash(np.floor(U * 2).astype(np.int64), np.floor(V * 2).astype(np.int64),
                  np.floor(Z * 2).astype(np.int64), seed=9)
        return np.asarray(foam, float)[None] * (0.9 + 0.1 * k)[:, None]
    L.box(3.6, 5.0, 0, 12.4, 11.0, 5.6, speck, n=0.02)
    L.box(3.2, 4.6, 5.6, 12.8, 11.4, 6.8, speck, n=0.02)
    L.box(3.6, 5.0, 5.4, 12.4, 11.0, 5.7, mul(foam, 0.8), n=0, paint=True)
    strap = C((52, 92, 170))
    L.box(3.0, 7.4, 0, 13.0, 8.6, 7.1, strap, n=0.03)
    L.cut(3.6, 7.0, 0, 12.4, 9.0, 6.8)
    L.box(3.6, 5.0, 0, 12.4, 11.0, 5.6, speck, n=0.02)
    L.box(3.2, 4.6, 5.6, 12.8, 11.4, 6.8, speck, n=0.02)
    L.box(3.0, 7.4, 6.8, 13.0, 8.6, 7.1, strap, n=0.03)
    L.box(3.0, 7.4, 0, 3.6, 8.6, 6.8, strap, n=0.03)
    L.box(12.4, 7.4, 0, 13.0, 8.6, 6.8, strap, n=0.03)
    L.seg((6.0, 8.0, 7.1), (8.0, 8.0, 9.2), 0.35, strap)                            # handle loop
    L.seg((8.0, 8.0, 9.2), (10.0, 8.0, 7.1), 0.35, strap)
    L.cylu(13.2, 0.7, 0.7, 9.0, 11.2, C((200, 202, 204)), n=0.03)                  # can
    L.cylu(13.2, 0.7, 0.72, 9.6, 10.6, C((190, 40, 34)), n=0.02, paint=True)
    wear(m, 0.1, 4, 0.06)


# ======================================================================================
# FEIRA (street market)
# ======================================================================================
def fresh(rgb, f=1.1):
    """Unmuted, slightly brightened colour for goods under an awning or a
    roof: the renderer darkens everything with cover above it (x0.74)."""
    return mul(rgb, f)


FEIRA_WOOD = C((176, 104, 46))
FEIRA_WOOD_D = C((118, 64, 28))
STALL_STEEL = C((150, 154, 160))
CANVAS_Y = C((242, 196, 74), 0.95, 0.97)
TRAY = C((182, 186, 190))
ORANGES = [fresh((240, 132, 26)), fresh((248, 150, 34)), fresh((230, 116, 22))]
TOMATOES = [fresh((222, 44, 30)), fresh((206, 34, 26)), fresh((236, 66, 40))]
LIMES = [fresh((104, 168, 44)), fresh((86, 150, 36)), fresh((124, 184, 56))]
LEMONS = [fresh((236, 206, 48)), fresh((246, 222, 70)), fresh((222, 188, 40))]
GREENS = [fresh((70, 150, 52)), fresh((92, 172, 60)), fresh((56, 128, 42))]


def market_awning(L, u0, v0, u1, v1, z_eave, z_ridge, v_ridge, hip, cols, w, thick=0.9,
                  valance=1.4, scallop=0.0, period=2.6, end_col=None, trim=None, shade=None):
    """Market awning over [u0, u1] x [v0, v1] (local): a ridge along u at
    v_ridge (height z_ridge), long slopes down to z_eave at v0 and v1, and
    hip ends `hip` long at each u end. Stripes `w` wide across u (running
    down the slopes) cycle through cols; the hip ends take end_col. A
    valance `valance` deep hangs at the eaves (scalloped when scallop > 0),
    with an optional trim line along the eave. `shade(U, V, Z, c)` may
    post-process the colours (stains)."""
    cs = np.asarray(cols, float)
    ec = np.asarray(end_col if end_col is not None else cols[0], float)
    sf = (z_ridge - z_eave) / (v1 - v_ridge)
    sb = (z_ridge - z_eave) / (v_ridge - v0)
    se = (z_ridge - z_eave) / hip

    def planes(U, V):
        sl = np.minimum(z_ridge - sf * (V - v_ridge), z_ridge - sb * (v_ridge - V))
        ep = np.minimum(z_eave + se * (U - u0), z_eave + se * (u1 - U))
        return np.minimum(sl, ep), ep < sl

    def edge(U, V):
        du = np.minimum(U - u0, u1 - U)
        dv = np.minimum(V - v0, v1 - V)
        return np.minimum(du, dv), du < dv

    def drop(U, V, on_end):
        if scallop <= 0:
            return np.full(U.shape, valance)
        s = np.where(on_end, V - v0, U - u0)
        ph = (s / period) % 1.0
        return valance * (1.0 - scallop + scallop * np.sin(ph * np.pi))

    def fn(U, V, Z):
        top, _ = planes(U, V)
        d, on_end = edge(U, V)
        shell = (Z <= top) & (Z > top - thick)
        val = (d < 0.6) & (Z <= z_eave) & (Z > z_eave - thick - drop(U, V, on_end))
        return shell | val

    def col(U, V, Z):
        top, end = planes(U, V)
        d, on_end = edge(U, V)
        k = np.floor((U - u0) / w).astype(int) % len(cs)
        c = cs[k].copy()
        c[end | ((d < 0.6) & on_end)] = ec
        if trim is not None:
            c[(d < 0.6) & ~on_end & (Z > z_eave - thick - 0.55) & (Z < z_eave - thick + 0.05)] = trim
        c[(d < 0.6) & (Z < z_eave - thick)] *= 0.9                       # valance a shade darker
        if shade is not None:
            c = shade(U, V, Z, c)
        return c
    L.put(u0, v0, z_eave - thick - valance - 0.2, u1, v1, z_ridge + 0.1, fn, col, n=0.025)

    def under(u, v):
        t, _ = planes(np.array([u], float), np.array([v], float))
        return float(t[0]) - thick
    return under


def stall_post(L, u, v, z1, col, round_=False, r=0.7):
    """Square wooden post (side 2r) or round steel tube centred on (u, v)."""
    if round_:
        L.cyl(u, v, r, 0, z1, col, n=0.03)
        L.box(u - r - 0.25, v - r - 0.25, 0, u + r + 0.25, v + r + 0.25, 0.6, mul(col, 0.7), n=0.02)
    else:
        L.box(u - r, v - r, 0, u + r, v + r, z1, planks(col, lambda U, V, Z: Z, w=40, seed=4), n=0.05)


def plank_skirt(L, u0, u1, v0, v1, z0, z1, col, vertical=True, w=2.0, seed=12):
    """Board panel (the front of a counter): vertical or horizontal boards."""
    if vertical:
        f = planks(col, lambda U, V, Z: U, w=w, seed=seed, lo=0.8, hi=1.1)
    else:
        f = planks(col, lambda U, V, Z: Z, w=w, seed=seed, lo=0.8, hi=1.1)
    L.box(u0, v0, z0, u1, v1, z1, f, n=0.05)


def heap_balls(L, rng, u0, v0, u1, v1, z0, r, cols, layers=2, spot=None, squash=0.92, zf=None):
    """A mound of round produce on [u0,u1]x[v0,v1] standing on z0 (or on the
    surface zf(v) when given)."""
    pts = heap(rng, u0, v0, u1, v1, z0, r, layers=layers)
    if zf is not None:
        pts = [(u, v, z - z0 + zf(v)) for (u, v, z) in pts]
    balls(L, rng, pts, r, cols, squash=squash, spot=spot)


def banana_hand(L, rng, u, v, z, ang=0.0, n=5, length=4.2, col=None):
    """A hand of bananas lying on the counter: fingers fan out from the
    crown at (u, v, z) towards angle `ang` (radians from +v towards +u)
    and curve up at the tips."""
    col = col or fresh((246, 204, 36), 1.05)
    d = np.array([np.sin(ang), np.cos(ang)])
    s = np.array([d[1], -d[0]])
    base = np.array([u, v, z + 0.7])
    for k in range(n):
        t = (k - (n - 1) / 2) / max(1, n - 1)
        off = s * t * 2.6
        lift = 0.35 * (k % 2)
        mid = base + np.array([*(d * length * 0.5 + off * 0.8), 0.2 + lift])
        tip = base + np.array([*(d * length + off * 1.35), 1.3 + lift])
        c = mul(col, rng.uniform(0.9, 1.06))
        L.seg(base, mid, 0.62, c, r1=0.72, n=0.04)
        L.seg(mid, tip, 0.72, c, r1=0.42, n=0.04)
        L.ell(tip[0], tip[1], tip[2], 0.32, 0.32, 0.32, C((96, 70, 30)), n=0)
    L.ell(base[0], base[1], base[2] + 0.1, 0.75, 0.75, 0.75, C((150, 140, 50)), n=0.05)


def pineapple(L, rng, u, v, z, h=3.8, r=1.25):
    """Upright pineapple: a diamond-patterned body and a spiky green crown."""
    body = np.asarray(fresh((214, 156, 52)), float)
    dark = np.asarray(fresh((150, 96, 30)), float)

    def col(U, V, Z):
        a = np.floor((U + V + Z * 1.4) * 1.1).astype(int)
        b = np.floor((U - V - Z * 1.4) * 1.1).astype(int)
        c = np.where(((a + b) % 2 == 0)[:, None], body[None], (body * 0.85)[None])
        c[(a % 2 == 0) & (b % 2 == 0)] = dark
        return c
    L.ell(u, v, z + h / 2, r, r, h / 2, col, n=0.03)
    for k in range(7):
        a = k / 7 * 2 * np.pi + rng.uniform(-0.2, 0.2)
        ln = rng.uniform(1.6, 2.6)
        el = rng.uniform(0.9, 1.3)
        p0 = (u, v, z + h - 0.2)
        p1 = (u + np.cos(a) * np.cos(el) * ln, v + np.sin(a) * np.cos(el) * ln, z + h - 0.2 + np.sin(el) * ln)
        L.seg(p0, p1, 0.42, fresh((70, 132, 52)), r1=0.25, n=0.05)
    L.seg((u, v, z + h - 0.3), (u, v, z + h + 2.4), 0.45, fresh((84, 148, 58)), r1=0.25, n=0.04)


def melon(L, rng, u, v, z, ru=1.9, rv=1.5, rz=1.45, col=None):
    """Lying melon with a faint lighter netting."""
    base = np.asarray(col or fresh((150, 178, 72)), float)

    def fn(U, V, Z):
        net = (np.abs(np.sin(U * 2.4 + V * 1.3)) < 0.22) | (np.abs(np.sin(V * 2.4 - Z * 1.6)) < 0.22)
        c = np.broadcast_to(base, (len(U), 3)).copy()
        c[net] = base * 1.12
        return c
    L.ell(u, v, z + rz * 0.92, ru, rv, rz, fn, n=0.04)


def eggplant(L, rng, u, v, z, ang, ln=3.4, r=0.95):
    d = np.array([np.sin(ang), np.cos(ang)])
    a = np.array([u, v, z + r * 0.9]) - np.array([*(d * ln / 2), 0])
    b = a + np.array([*(d * ln), 0.15])
    L.seg(a, b, r * 0.75, fresh((74, 36, 84), 1.15), r1=r, n=0.04)
    L.seg(a - np.array([*(d * 0.7), 0]), a, 0.55, fresh((70, 120, 52)), n=0.03)


def lettuce(L, rng, u, v, z, r=1.7, col=None):
    """Head of lettuce: a squashed ball with darker outer leaves."""
    c0 = np.asarray(col or fresh((112, 182, 62)), float)

    def fn(U, V, Z):
        k = ihash(np.floor(np.arctan2(V - v, U - u) * 3).astype(np.int64),
                  np.floor(Z * 1.5).astype(np.int64), seed=5)
        out = np.sqrt((U - u) ** 2 + (V - v) ** 2) > r * 0.6
        return c0[None] * np.where(out, 0.8 + 0.2 * k, 1.05 + 0.1 * k)[:, None]
    L.ell(u, v, z + r * 0.72, r, r, r * 0.8, fn, n=0.04)


def carrots(L, rng, u0, u1, v0, v1, z, n=8):
    """Carrots lying side by side pointing to the front, green tops at the back."""
    for k in range(n):
        u = u0 + (u1 - u0) * (k + 0.5) / n + rng.uniform(-0.2, 0.2)
        zz = z + 0.6 + (k % 2) * 0.55
        L.seg((u, v0 + 0.8, zz), (u + rng.uniform(-0.4, 0.4), v1 - 0.2, zz), 0.62,
              fresh((242, 120, 28)), r1=0.22, n=0.05)
        L.seg((u, v0 + 0.9, zz), (u + rng.uniform(-0.6, 0.6), v0 - 0.6, zz + 1.0), 0.3,
              fresh((84, 150, 50)), n=0.05)


def hanging_bunch(L, rng, u, v, z_top, ln=6.0, cols=None):
    """A string of produce hanging from a beam: a cord and a teardrop
    cluster of small peppers / onions."""
    cols = cols or [fresh((226, 74, 34)), fresh((240, 120, 36)), fresh((206, 52, 30))]
    L.box(u - 0.25, v - 0.25, z_top - 1.4, u + 0.25, v + 0.25, z_top, C((120, 100, 70)), n=0)
    zc = z_top - 1.4
    for k in range(22):
        t = k / 21
        rr = 0.5 + 1.3 * np.sin(np.pi * min(1.0, t * 1.25)) * (1 - 0.4 * t)
        a = k * 2.4
        pu = u + np.cos(a) * rr * 0.75
        pv = v + np.sin(a) * rr * 0.75
        pz = zc - t * ln
        c = cols[int(rng.integers(len(cols)))]
        L.ell(pu, pv, pz, 0.62, 0.62, 0.8, c, n=0.04)
    L.ell(u, v, zc - 0.4, 0.55, 0.55, 0.5, fresh((80, 140, 50)), n=0.02)


@prop9("barraca_frutas", foot=(2, 1), h=40)
def barraca_frutas(m, r):
    """Fruit stall: green and white striped awning on wooden posts, a
    two-tier counter (melons, aubergines and pineapples at the back; beets,
    carrots, bananas, limes and oranges at the front) and a red and a green
    crate of greens on the ground in front."""
    L = Local(m)
    rng = np.random.default_rng(31)
    wood = FEIRA_WOOD
    # posts (front posts stand at the counter's front edge)
    posts = [(1.6, 1.7), (16.0, 1.7), (30.4, 1.7), (1.6, 11.0), (30.4, 11.0)]
    # counter: top, raised back tier, front lip, board front, side boards
    L.box(1.0, 2.4, 13.4, 31.0, 10.8, 14.4, planks(mix(wood, CREAM, 0.15), lambda U, V, Z: U, w=3.2, seed=2))
    L.box(2.4, 2.4, 14.4, 29.6, 6.0, 17.0, planks(mul(wood, 0.9), lambda U, V, Z: U, w=3.2, seed=3))
    L.box(1.0, 10.0, 14.4, 31.0, 10.8, 15.6, mix(wood, CREAM, 0.2), n=0.04)
    plank_skirt(L, 1.0, 31.0, 9.4, 10.2, 0, 13.4, FEIRA_WOOD_D, vertical=False, w=2.2)
    for u in (1.0, 30.2):
        L.box(u, 2.4, 0, u + 0.8, 10.2, 13.4, FEIRA_WOOD_D, n=0.05)
    # back tier: melons, aubergines, pineapples
    for k, u in enumerate((4.6, 8.2)):
        melon(L, rng, u, 4.2, 17.0)
    melon(L, rng, 6.4, 4.6, 19.4, ru=1.7, rv=1.4, rz=1.3)
    for k in range(5):
        eggplant(L, rng, 11.8 + k * 1.5, 4.2 + (k % 2) * 0.5, 17.0 + (k % 3 == 1) * 1.2, 0.35 * (k % 3 - 1))
    for u in (20.6, 23.8, 27.0):
        pineapple(L, rng, u, 4.2, 17.0)
    # front tier, left to right
    crate(L, 2.2, 6.2, 14.4, 7.4, 9.9, 2.8, fresh((206, 66, 132)), slots=False)
    heap_balls(L, rng, 2.7, 6.6, 6.9, 9.5, 15.4, 0.95, [fresh((128, 32, 70)), fresh((150, 40, 82))], layers=1)
    carrots(L, rng, 7.7, 11.3, 6.3, 9.9, 14.4, n=5)
    banana_hand(L, rng, 12.8, 6.6, 14.4, ang=0.25, n=5, length=3.4)
    banana_hand(L, rng, 16.0, 6.4, 14.4, ang=-0.1, n=5, length=3.5)
    banana_hand(L, rng, 14.4, 7.2, 15.8, ang=0.05, n=4, length=3.0)
    heap_balls(L, rng, 19.2, 6.3, 22.4, 9.8, 14.4, 0.95, LIMES, layers=2)
    heap_balls(L, rng, 22.6, 6.3, 29.8, 9.8, 14.4, 1.2, ORANGES, layers=2, spot=C((96, 110, 40)))
    # crates on the ground in front of the counter
    crate(L, 7.0, 10.9, 0, 15.6, 15.6, 5.4, fresh((212, 56, 40)))
    for (u, v) in ((9.2, 12.4), (11.6, 13.6), (13.6, 12.2), (9.6, 14.4), (13.4, 14.4)):
        lettuce(L, rng, u, v, 4.0, r=1.25)
    crate(L, 16.2, 10.9, 0, 24.6, 15.6, 5.4, fresh((48, 156, 76)))
    heap_balls(L, rng, 16.8, 11.4, 24.0, 15.1, 4.4, 0.85, LIMES + [fresh((60, 120, 40))], layers=1)
    # awning (green and white), posts up to its underside
    under = market_awning(L, 0.4, 0.3, 31.6, 15.7, 30.6, 37.2, 5.2, 3.6,
                          [fresh((46, 150, 64), 1.0), fresh((240, 238, 222), 1.0)], 32.0 / 7,
                          trim=fresh((196, 214, 86), 1.0))
    for (u, v) in posts:
        stall_post(L, u, v, under(u, v) + 0.4, wood)
    wear(m, 0.14, 8, 0.07)


@prop9("barraca_verduras", foot=(2, 1), h=40)
def barraca_verduras(m, r):
    """Vegetable stall: blue and white striped awning on grey steel tubes,
    strings of peppers hanging from the front beam, a wooden counter with a
    blue crate of lettuces and bunches of greens, and stacked yellow, red and
    kraft crates of limes and oranges on the right."""
    L = Local(m)
    rng = np.random.default_rng(37)
    steel = STALL_STEEL
    posts = [(1.6, 1.7), (16.0, 1.7), (30.4, 1.7), (1.6, 11.0), (30.4, 11.0)]
    # wooden counter on the left half
    L.box(1.0, 2.4, 12.8, 16.6, 10.4, 13.8, planks(mix(FEIRA_WOOD, CREAM, 0.1), lambda U, V, Z: U, w=3.0, seed=4))
    plank_skirt(L, 1.0, 16.6, 9.4, 10.2, 0, 12.8, FEIRA_WOOD, vertical=False, w=2.4, seed=5)
    L.box(1.0, 2.4, 0, 1.8, 10.2, 12.8, FEIRA_WOOD_D, n=0.05)
    crate(L, 2.0, 5.2, 13.8, 13.6, 10.2, 3.4, fresh((60, 112, 200)))
    for (u, v) in ((3.8, 6.8), (6.6, 8.4), (9.4, 6.8), (12.0, 8.4), (4.2, 8.8), (9.6, 8.9)):
        lettuce(L, rng, u, v, 14.6, r=1.45)
    # bunches of greens standing at the back of the counter
    for k in range(9):
        u = 2.4 + k * 1.6
        h = rng.uniform(4.0, 6.0)
        L.ell(u, 3.6, 13.8 + h / 2, 0.9, 0.9, h / 2, GREENS[k % 3], n=0.06)
        L.ell(u + 0.3, 3.9, 13.8 + h - 0.4, 1.2, 0.8, 1.0, mul(GREENS[(k + 1) % 3], 1.1), n=0.06)
    # stacked crates on the right
    yel = fresh((240, 196, 40))
    crate(L, 16.8, 9.8, 0, 23.6, 15.6, 6.2, yel)
    crate(L, 16.8, 9.8, 6.2, 23.6, 15.6, 6.2, C((206, 172, 120), 1.0, 1.0))
    heap_balls(L, rng, 17.3, 10.3, 23.1, 15.1, 11.2, 0.85, LIMES, layers=2)
    crate(L, 24.0, 9.8, 0, 30.8, 15.6, 6.2, fresh((214, 60, 44)))
    heap_balls(L, rng, 24.5, 10.3, 30.3, 15.1, 5.0, 1.1, GREENS, layers=1)
    # back right: a counter with a yellow crate of oranges
    L.box(16.6, 2.4, 9.2, 31.0, 9.6, 10.2, mix(FEIRA_WOOD, CREAM, 0.1), n=0.04)
    L.box(16.6, 8.8, 0, 31.0, 9.6, 9.2, FEIRA_WOOD_D, n=0.05)
    crate(L, 22.4, 2.8, 10.2, 30.6, 9.4, 5.4, yel)
    heap_balls(L, rng, 22.9, 3.3, 30.1, 8.9, 14.4, 0.95, ORANGES, layers=2)
    crate(L, 16.8, 2.8, 10.2, 22.0, 8.4, 3.6, yel)
    carrots(L, rng, 17.2, 21.6, 3.2, 8.0, 12.6, n=4)
    # awning; posts are steel tubes; a beam along the front with hanging produce
    under = market_awning(L, 0.4, 0.3, 31.6, 15.7, 30.6, 37.2, 5.2, 3.6,
                          [fresh((44, 92, 196), 1.0), fresh((242, 242, 236), 1.0)], 32.0 / 7,
                          trim=fresh((242, 242, 236), 1.0))
    for (u, v) in posts:
        stall_post(L, u, v, under(u, v) + 0.4, steel, round_=True)
    L.cylu(11.0, 30.4, 0.5, 1.6, 30.4, steel, n=0.03)
    for (u, ln) in ((6.0, 6.5), (12.0, 5.5), (18.2, 6.8), (24.6, 6.0)):
        hanging_bunch(L, rng, u, 11.0, 29.9, ln=ln)
    wear(m, 0.12, 8, 0.06)


@prop9("barraca_vermelha", foot=(2, 1), h=40)
def barraca_vermelha(m, r):
    """Market stall with a red and white striped awning: a wooden frame with
    a flat top of patched tarps, a scalloped awning sloping to the front, a
    striped side curtain, a sloping counter of trays (lemons, bananas,
    tomatoes, limes) and four crates of produce on the ground in front."""
    L = Local(m)
    rng = np.random.default_rng(41)
    wood = C((184, 120, 62))
    red, white = fresh((226, 50, 40), 1.0), fresh((246, 242, 236), 1.0)
    # frame: posts, top rails, a cross bar and braces at the back
    for (u, v, z1) in ((1.6, 1.6, 34.0), (16.0, 1.6, 34.0), (30.4, 1.6, 34.0), (1.6, 10.0, 34.0),
                       (30.4, 10.0, 34.0)):
        stall_post(L, u, v, z1, wood, r=0.75)
    L.box(0.8, 0.8, 22.0, 31.2, 2.4, 22.8, mul(wood, 0.9), n=0.04)
    L.box(0.8, 1.0, 12.0, 2.4, 10.8, 12.8, mul(wood, 0.9), n=0.04)
    L.seg((2.0, 1.6, 22.6), (2.0, 8.0, 28.0), 0.45, mul(wood, 0.85))
    # sloping counter with trays
    def zt(v):
        return 15.6 - (v - 2.4) * 0.3
    L.put(1.0, 2.4, 11.0, 31.0, 10.6, 16.8,
          lambda U, V, Z: (Z <= zt(V)) & (Z > zt(V) - 1.0), mix(wood, CREAM, 0.1), n=0.04)
    L.box(1.0, 9.8, 0, 31.0, 10.6, 13.0, planks(mul(wood, 0.8), lambda U, V, Z: U, w=2.6, seed=6), n=0.05)
    trays = ((2.0, 8.8, fresh((52, 110, 64))), (9.2, 15.6, fresh((60, 120, 70))),
             (16.0, 22.6, fresh((56, 60, 66))), (23.0, 29.8, fresh((52, 110, 64))))
    for (a, b, tc) in trays:
        L.put(a, 2.8, 10.0, b, 10.0, 17.5,
              lambda U, V, Z: (Z <= zt(V) + 0.9) & (Z > zt(V) - 0.2), tc, n=0.03)
    heap_balls(L, rng, 2.4, 3.2, 8.4, 9.6, 0, 0.85, LEMONS, layers=2, zf=lambda v: zt(v) + 0.6)
    for (u, v, a) in ((10.6, 3.4, 0.5), (13.4, 3.6, 0.2), (11.2, 6.4, 0.4), (14.0, 6.6, 0.1)):
        banana_hand(L, rng, u, v, zt(v + 2) + 0.5, ang=a, n=4, length=3.0)
    heap_balls(L, rng, 16.4, 3.2, 22.2, 9.6, 0, 0.95, TOMATOES, layers=2, spot=fresh((70, 120, 40)),
               zf=lambda v: zt(v) + 0.6)
    heap_balls(L, rng, 23.4, 3.2, 29.4, 9.6, 0, 0.95, LIMES + [fresh((70, 130, 50))], layers=2,
               zf=lambda v: zt(v) + 0.6)
    # crates on the ground: green, red, grey and two yellow
    yel = fresh((236, 186, 36))
    crate(L, 1.0, 10.9, 0, 7.8, 15.7, 5.4, fresh((58, 104, 74)))
    heap_balls(L, rng, 1.5, 11.4, 7.3, 15.2, 4.2, 0.9, LEMONS, layers=1)
    crate(L, 8.2, 10.9, 0, 15.4, 15.7, 5.4, fresh((214, 52, 42)))
    heap_balls(L, rng, 8.7, 11.4, 14.9, 15.2, 4.2, 0.95, TOMATOES, layers=1, spot=fresh((70, 120, 40)))
    crate(L, 15.8, 10.9, 0, 23.0, 15.7, 5.4, fresh((150, 152, 150)))
    heap_balls(L, rng, 16.3, 11.4, 22.5, 15.2, 4.2, 0.9, LIMES + LEMONS + ORANGES[:1], layers=1)
    crate(L, 23.4, 10.9, 0, 30.8, 15.7, 5.4, yel)
    crate(L, 23.4, 10.9, 5.4, 30.8, 15.7, 5.4, yel)
    heap_balls(L, rng, 23.9, 11.4, 30.3, 15.2, 9.6, 0.98, ORANGES, layers=2, spot=C((96, 110, 40)))
    # flat top of patched tarps
    tarp = [C((150, 150, 146)), C((196, 128, 74)), C((132, 138, 140)), C((188, 150, 96))]

    def tarps(U, V, Z):
        k = np.floor((U + 0.4) / 8.0).astype(int) % len(tarp)
        c = np.asarray(tarp, float)[k]
        streak = ihash(np.floor(U * 1.5).astype(np.int64), seed=8) > 0.82
        c[streak] *= 1.12
        return c
    L.box(0.2, 0.2, 34.0, 31.8, 11.2, 35.0, tarps, n=0.05)
    L.box(0.2, 0.2, 33.0, 31.8, 0.8, 34.0, C((110, 110, 108)), n=0.03)
    L.box(0.2, 10.6, 33.0, 31.8, 11.2, 34.0, C((110, 110, 108)), n=0.03)
    # striped awning sloping to the front, scalloped edge
    def aw(U, V, Z):
        top = 33.8 - (V - 10.6) * 1.15
        return (Z <= top) & (Z > top - 0.9)
    st = stripes([red, white], lambda U, V, Z: U - 0.2, 2.0)
    L.put(0.2, 10.6, 26.0, 31.8, 15.8, 34.0, aw, st, n=0.025)

    def sc(U, V, Z):
        ph = ((U - 0.2) / 2.0) % 1.0
        return Z > 27.1 - 1.6 * np.sin(ph * np.pi)
    L.put(0.2, 15.2, 25.0, 31.8, 15.8, 27.4, sc, lambda U, V, Z: st(U, V, Z) * 0.9, n=0.025)
    # side curtain at the left end
    def folds(U, V, Z):
        return np.abs(U - (0.9 + 0.35 * np.sin(V * 1.6))) < 0.45
    L.put(0.2, 1.2, 17.0, 1.8, 10.4, 33.0, folds, stripes([red, white], lambda U, V, Z: V, 1.4), n=0.03)
    wear(m, 0.12, 8, 0.07)


@prop9("barraca_pastel", foot=(2, 1), h=40)
def barraca_pastel(m, r):
    """Pastel stall: a stained yellow canvas roof on wooden posts, a plank
    counter with trays of pastéis, coxinhas and round salgados, a green
    price tag, and a dial scale on the ground at the front."""
    L = Local(m)
    rng = np.random.default_rng(43)
    wood = FEIRA_WOOD
    posts = [(1.6, 1.7), (16.0, 1.7), (30.4, 1.7), (1.6, 11.0), (30.4, 11.0)]
    L.box(1.0, 2.4, 13.4, 31.0, 11.0, 14.4, planks(mix(wood, CREAM, 0.15), lambda U, V, Z: U, w=3.2, seed=7))
    L.box(1.0, 10.2, 14.4, 31.0, 11.0, 15.2, mix(wood, CREAM, 0.2), n=0.04)
    plank_skirt(L, 1.0, 31.0, 9.6, 10.4, 0, 13.4, wood, vertical=True, w=2.2, seed=8)
    for u in (1.0, 30.2):
        L.box(u, 2.4, 0, u + 0.8, 10.4, 13.4, FEIRA_WOOD_D, n=0.05)
    # trays: pastéis (half moons), round salgados, coxinhas
    for (a, b) in ((3.0, 11.0), (11.8, 19.8), (20.6, 28.6)):
        L.box(a, 3.4, 14.4, b, 10.0, 14.9, TRAY, n=0.02)
        L.box(a + 0.5, 3.9, 14.6, b - 0.5, 9.5, 15.0, mul(TRAY, 0.8), n=0.02, paint=True)
    gold = [fresh((230, 170, 70)), fresh((222, 156, 58)), fresh((238, 186, 90))]
    for (u, v) in [(4.6 + 2.4 * i, 5.2 + 2.6 * j) for i in range(3) for j in range(2)]:
        c = gold[int(rng.integers(3))]
        L.put(u - 1.6, v - 1.1, 14.9, u + 1.6, v + 1.2, 16.6,
              lambda U, V, Z, u=u, v=v: (((U - u) / 1.5) ** 2 + ((V - v) / 1.1) ** 2 <= 1) & (V >= v - 0.4)
              & (Z < 15.6 + 0.8 * np.clip(1 - ((U - u) / 1.5) ** 2, 0, 1)), c, n=0.05)
        L.box(u - 1.5, v - 0.4, 14.9, u + 1.5, v, 15.5, mul(c, 1.1), n=0.03)
    for (u, v) in [(13.2 + 2.0 * i, 5.0 + 2.4 * j) for i in range(4) for j in range(2)]:
        L.ell(u, v, 16.0, 1.05, 1.05, 0.95, gold[int(rng.integers(3))], n=0.05)
    for (u, v) in [(22.0 + 1.9 * i, 5.0 + 2.6 * j) for i in range(4) for j in range(2)]:
        L.put(u - 1.0, v - 1.0, 14.9, u + 1.0, v + 1.0, 18.4,
              lambda U, V, Z, u=u, v=v: (U - u) ** 2 + (V - v) ** 2
              <= np.clip(0.95 - np.maximum(Z - 16.0, 0) * 0.38, 0, 1) ** 2 * 1.0, fresh((206, 120, 44)), n=0.05)
    # stacked round salgados in a heap at the back
    heap_balls(L, rng, 3.0, 2.4, 28.6, 3.8, 14.4, 0.7, gold, layers=1)
    # green price tag on the front left post, a few paper bags
    L.box(2.6, 11.0, 9.6, 6.4, 11.4, 13.0, fresh((56, 150, 92)), n=0.02)
    L.box(3.0, 11.3, 11.6, 6.0, 11.5, 12.2, WHITE, n=0, paint=True)
    L.box(3.0, 11.3, 10.4, 5.0, 11.5, 11.0, WHITE, n=0, paint=True)
    for k in range(3):
        L.box(1.4 + k * 0.6, 8.2 - k * 1.8, 15.2, 3.0 + k * 0.6, 9.8 - k * 1.8, 17.4 - k * 0.3,
              C((236, 228, 206)), n=0.04)
    # dial scale on the ground in front of the right end
    sb = C((150, 170, 196))
    L.box(22.0, 11.6, 0, 28.0, 15.6, 1.4, mul(sb, 0.8), n=0.02)
    L.box(22.4, 12.0, 1.4, 27.6, 15.2, 1.9, STEEL, n=0.02)
    L.box(24.4, 11.8, 1.9, 25.6, 12.8, 8.0, mul(sb, 0.9), n=0.02)
    L.cylv(25.0, 10.8, 2.8, 11.8, 13.0, WHITE, n=0.02)
    L.cylv(25.0, 10.8, 2.2, 12.5, 13.0, fresh((70, 140, 214)), n=0.02, paint=True)
    L.box(24.75, 12.5, 10.75, 25.25, 13.0, 12.6, DARK, n=0, paint=True)
    # canvas roof: one yellow, stained, a hip at each end
    stain_c = np.asarray(C((196, 110, 40)), float)

    def stains(U, V, Z, c):
        for (su, sv, ru, rv) in ((9.0, 6.5, 3.0, 1.6), (21.0, 5.8, 2.6, 1.4)):
            d = ((U - su) / ru) ** 2 + ((V - sv) / rv) ** 2
            w = np.clip(1.2 - d, 0, 1)[:, None] * 0.75
            c = c * (1 - w) + stain_c[None] * w
        return c
    under = market_awning(L, 0.4, 0.3, 31.6, 15.7, 30.6, 36.6, 6.0, 4.2, [CANVAS_Y], 32.0,
                          valance=1.0, trim=mul(CANVAS_Y, 1.06), shade=stains)
    for (u, v) in posts:
        stall_post(L, u, v, under(u, v) + 0.4, wood)
    wear(m, 0.14, 8, 0.08)


@prop9("barraca_bebidas", foot=(2, 1), h=40)
def barraca_bebidas(m, r):
    """Drinks stall: a yellow pyramid tent with a scalloped valance on
    wooden posts, a plank counter with jars of sweets, bottles and bowls,
    and a cool box and shelf of bottles at the back."""
    L = Local(m)
    rng = np.random.default_rng(47)
    wood = FEIRA_WOOD
    posts = [(1.6, 1.7), (30.4, 1.7), (1.6, 11.0), (30.4, 11.0)]
    # counter: grey-blue top, boards painted blue in patches
    L.box(1.0, 2.4, 13.4, 31.0, 11.0, 14.4, C((140, 146, 150)), n=0.04)
    L.box(1.0, 10.2, 13.0, 31.0, 11.0, 14.6, wood, n=0.04)

    def boards(U, V, Z):
        k = np.floor(U / 2.2).astype(np.int64)
        f = 0.8 + 0.3 * ihash(k, seed=9)
        c = np.asarray(wood, float)[None] * f[:, None]
        blue = ihash(k, np.floor(Z / 3.0).astype(np.int64), seed=10) > 0.72
        c[blue] = np.asarray(C((70, 110, 170)), float)
        c[(U - k * 2.2) < 0.5] *= 0.62
        return c
    L.box(1.0, 9.6, 0, 31.0, 10.4, 13.0, boards, n=0.05)
    for u in (1.0, 30.2):
        L.box(u, 2.4, 0, u + 0.8, 10.4, 13.4, FEIRA_WOOD_D, n=0.05)
    # cool box and a shelf of bottles at the back
    L.box(3.0, 2.0, 0, 10.4, 6.4, 15.0, C((210, 212, 210)), n=0.03)
    L.box(3.0, 2.0, 15.0, 10.4, 6.4, 15.8, C((90, 140, 190)), n=0.02)
    L.box(19.0, 1.0, 0, 30.0, 3.4, 22.0, FEIRA_WOOD_D, n=0.05)
    L.box(19.0, 3.4, 15.0, 30.0, 4.6, 15.6, FEIRA_WOOD_D, n=0.04)
    bottle_row(L, rng, 19.75, 29.5, 2.25, 22.0, h=5.6, step=1.5, fill=0.9)
    bottle_row(L, rng, 19.75, 29.5, 4.25, 15.6, h=5.0, step=1.5, fill=0.8)
    bottle_row(L, rng, 3.75, 9.75, 4.25, 15.8, h=5.4, step=2.0, fill=1.0)
    # on the counter: jars, bottles, bowls of sweets
    def jar(u, v, fill, h=3.4, rr=1.25):
        L.cyl(u, v, rr, 14.4, 14.4 + h, mix(G_CLEAR, WHITE, 0.2), n=0.03)
        L.cyl(u, v, rr - 0.3, 14.6, 14.4 + h * 0.75, fill, n=0.05)
        L.cyl(u, v, rr * 0.8, 14.4 + h, 14.4 + h + 0.6, C((200, 40, 34)), n=0.02)
        L.box(u - rr, v + rr * 0.2, 14.4 + h * 0.3, u - rr + 0.5, v + rr, 14.4 + h * 0.9,
              mix(G_CLEAR, GLINT, 0.7), n=0, paint=True)
    jar(3.6, 8.4, fresh((236, 136, 40)))
    jar(6.6, 8.6, fresh((214, 90, 40)), h=3.0)
    jar(13.4, 8.2, fresh((242, 180, 60)), h=4.6, rr=1.5)
    L.cyl(13.4, 8.2, 1.56, 16.0, 17.6, C((242, 236, 220)), n=0.02, paint=True)
    jar(25.6, 8.4, fresh((240, 150, 50)), h=3.6)

    def bowl(u, v, fill):
        L.put(u - 2.0, v - 2.0, 14.4, u + 2.0, v + 2.0, 16.4,
              lambda U, V, Z: (U - u) ** 2 + (V - v) ** 2 <= (1.3 + (Z - 14.4) * 0.35) ** 2,
              C((216, 210, 196)), n=0.03)
        L.ell(u, v, 16.3, 1.8, 1.8, 1.0, fill, n=0.05)
    bowl(9.8, 7.6, fresh((240, 168, 40)))
    bowl(17.8, 7.8, fresh((236, 120, 40)))
    bowl(22.0, 7.2, fresh((246, 184, 54)))
    for (u, v, c) in ((8.0, 5.2, G_GREEN), (10.0, 4.6, G_RED), (16.0, 5.0, G_BROWN), (20.2, 5.4, G_RED),
                      (27.6, 5.0, G_GREEN), (29.0, 7.4, G_AMBER)):
        bottle(L, u + 0.25, v + 0.25, 14.4, c, h=6.4, r=0.85, cap=CAPS[0], label=LABELS[3])
    # yellow pyramid tent with a scalloped valance
    under = market_awning(L, 0.4, 0.3, 31.6, 15.7, 30.2, 38.4, 7.0, 7.4, [fresh((246, 194, 54), 1.0)], 32.0,
                          valance=2.4, scallop=0.75, period=3.2, trim=None,
                          shade=lambda U, V, Z, c: c * (0.9 + 0.1 * np.cos((U + V) * 0.9))[:, None])
    for (u, v) in posts:
        stall_post(L, u, v, under(u, v) + 0.4, wood)
    wear(m, 0.14, 8, 0.07)


def caixote(L, u0, v0, z0, u1, v1, h, col):
    """Wooden fruit crate: two boards a side, each with a long dark slot,
    corner posts and an open top."""
    dk = mul(col, 0.42)
    L.box(u0, v0, z0, u1, v1, z0 + h, planks(col, lambda U, V, Z: Z - z0, w=h / 2, seed=13, seam=0.7), n=0.05)
    L.cut(u0 + 0.5, v0 + 0.5, z0 + 0.6, u1 - 0.5, v1 - 0.5, z0 + h + 0.1)
    for zz in (z0 + h * 0.25, z0 + h * 0.75):
        L.box(u0 + 1.0, v0 - 0.1, zz - 0.3, u1 - 1.0, v1 + 0.1, zz + 0.3, dk, n=0, paint=True)
        L.box(u0 - 0.1, v0 + 1.0, zz - 0.3, u1 + 0.1, v1 - 1.0, zz + 0.3, dk, n=0, paint=True)
    for (a, b) in ((u0, v0), (u1 - 0.6, v0), (u0, v1 - 0.6), (u1 - 0.6, v1 - 0.6)):
        L.box(a, b, z0, a + 0.6, b + 0.6, z0 + h, mul(col, 1.1), n=0.03)


@prop9("caixotes_frutas", h=16)
def caixotes_frutas(m, r):
    """Three stacks of two wooden fruit crates: bananas, tomatoes and limes."""
    L = Local(m)
    rng = np.random.default_rng(53)
    wood = C((206, 150, 86))
    h = 4.6
    for (u0, v0, u1, v1) in ((0.4, 4.4, 7.4, 10.2), (8.6, 0.4, 15.6, 6.2), (8.4, 9.4, 15.6, 15.4)):
        caixote(L, u0, v0, 0, u1, v1, h, wood)
        caixote(L, u0, v0, h, u1, v1, h, mul(wood, 1.04))
    for (u, v, a) in ((2.2, 5.0, 0.6), (4.4, 5.6, 0.3), (2.6, 7.4, 0.9), (4.8, 8.0, 0.4)):
        banana_hand(L, rng, u, v, 2 * h - 0.6, ang=a, n=4, length=2.8)
    heap_balls(L, rng, 9.1, 0.9, 15.1, 5.7, 2 * h - 0.4, 0.95, TOMATOES, layers=2, spot=fresh((70, 120, 40)))
    heap_balls(L, rng, 8.9, 9.9, 15.1, 14.9, 2 * h - 0.4, 0.9, LIMES, layers=2)
    wear(m, 0.12, 6, 0.06)


# ======================================================================================
# CARTS
# ======================================================================================
def cart_wheels(L, u_big, v0, v1, r_big=3.0, u_small=None, legs=None):
    """Two big wheels on an axle across the cart at u_big (outside the body
    sides v0/v1) and two small casters under the other end."""
    for v in (v0 - 0.6, v1 + 0.6):
        wheel(L, u_big, v, r_big, r_big, 1.0, axis="v", hub=C((150, 152, 156)))
    L.cylv(u_big, r_big, 0.35, v0 - 0.6, v1 + 0.6, STEEL_D, n=0)
    if u_small is not None:
        for v in (v0 + 1.2, v1 - 1.2):
            L.box(u_small - 0.3, v - 0.3, 1.6, u_small + 0.3, v + 0.3, 4.2, STEEL_D, n=0)
            wheel(L, u_small, v, 0.9, 0.9, 0.8, axis="v", hub=STEEL)


@prop9("carrinho_lanche", h=38)
def carrinho_lanche(m, r):
    """Corn-on-the-cob cart: an orange body on two big wheels and two
    casters, a steel top with a grey steamer box and a pile of corn cobs,
    and a red and yellow umbrella."""
    L = Local(m)
    rng = np.random.default_rng(61)
    body = fresh((252, 178, 60), 1.0)
    L.box(2.4, 4.6, 4.0, 13.6, 11.4, 13.0, body, n=0.03)
    L.box(2.4, 4.6, 4.0, 13.6, 11.4, 5.4, mul(body, 0.74), n=0.03)                  # lower band
    for (a, b) in ((3.4, 7.6), (8.4, 12.6)):                                            # door panels
        L.box(a, 11.4, 6.2, b, 11.9, 11.8, mul(body, 0.82), n=0.02)
        L.box(a + 0.5, 11.4, 6.7, b - 0.5, 11.9, 11.3, body, n=0.02)
        L.box(b - 1.4, 11.4, 8.6, b - 0.7, 12.0, 9.6, CHROME, n=0)
    L.box(2.0, 4.2, 13.0, 14.0, 11.8, 13.8, C((184, 186, 188)), n=0.02)                # steel top
    L.box(2.0, 11.2, 13.8, 14.0, 11.8, 14.4, C((160, 162, 166)), n=0.02)               # rim
    L.box(2.0, 4.2, 13.8, 14.0, 4.8, 14.4, C((160, 162, 166)), n=0.02)
    # steamer box on the left
    L.box(2.8, 5.2, 13.8, 7.4, 10.8, 17.6, C((156, 160, 162)), n=0.03)
    L.box(2.6, 5.0, 17.6, 7.6, 11.0, 18.2, C((120, 124, 128)), n=0.02)
    L.box(4.6, 7.6, 18.2, 5.6, 8.4, 18.8, DARK, n=0)
    # corn cobs piled on the right
    cob = fresh((246, 198, 50), 1.08)

    def kern(U, V, Z):
        k = ((np.floor(U * 2).astype(int) + np.floor(Z * 2).astype(int) + np.floor(V * 2).astype(int)) % 2 == 0)
        return np.where(k[:, None], np.asarray(cob)[None], np.asarray(mul(cob, 0.86))[None])
    for (u, v, z, a) in ((9.4, 6.2, 14.6, 0.5), (10.2, 8.2, 14.6, 0.6), (11.0, 10.0, 14.6, 0.5),
                         (9.8, 7.2, 16.0, 0.55), (10.6, 9.2, 16.0, 0.5)):
        d = np.array([np.cos(a), -np.sin(a)])
        p0 = (u - d[0] * 2.4, v - d[1] * 2.4, z)
        p1 = (u + d[0] * 2.4, v + d[1] * 2.4, z + 0.4)
        L.seg(p0, p1, 0.95, kern, r1=0.8, n=0.03)
        L.seg((p0[0] - d[0] * 0.6, p0[1] - d[1] * 0.6, z), p0, 0.6, C((150, 160, 90)), n=0.04)
    # handle at the left end, wheels
    L.box(0.6, 5.0, 11.6, 1.4, 11.0, 12.4, CHROME, n=0)
    for v in (5.4, 10.6):
        L.box(1.0, v - 0.3, 11.0, 2.6, v + 0.3, 12.4, CHROME, n=0)
    cart_wheels(L, 10.8, 4.6, 11.4, r_big=3.0, u_small=4.2)
    # umbrella
    L.cyl(8.0, 8.0, 0.4, 13.8, 34.6, C((222, 220, 214)), n=0.02)
    canopy(L, 8.0, 8.0, 34.8, 7.95, 0.42, [fresh((226, 48, 30), 1.0), fresh((248, 176, 30), 1.0)], panels=8,
           scallop=0.7, rot=0.4)
    wear(m, 0.12, 6, 0.06)


@prop9("carrinho_salgados", h=26)
def carrinho_salgados(m, r):
    """Snack cart: a scuffed grey steel body on two big wheels and two
    casters, with a glass display case of coxinhas and pastéis on top."""
    L = Local(m)
    rng = np.random.default_rng(67)
    steel = C((158, 162, 168))
    L.box(2.4, 4.4, 4.0, 13.6, 11.6, 13.0, steel, n=0.04)
    L.box(2.4, 4.4, 4.0, 13.6, 11.6, 4.8, mul(steel, 0.7), n=0.02)
    L.box(2.0, 4.0, 13.0, 14.0, 12.0, 13.8, mul(steel, 1.08), n=0.02)
    L.box(3.4, 11.6, 8.4, 6.8, 12.1, 10.8, C((236, 232, 220)), n=0.02)                 # label
    L.box(3.8, 11.6, 9.6, 6.4, 12.1, 10.0, C((120, 110, 100)), n=0, paint=True)
    m.stain(C((150, 96, 52)), 0.45, 0.35, 0.62, 0.8, zmax=13, seed=5)                  # rust
    # glass case: steel edges, open panes with glints, tray of salgados
    frame = C((120, 124, 130))
    pane_frame(L, 2.6, 13.4, 4.6, 11.4, 13.8, 21.4, frame, t=0.6)
    L.box(2.2, 4.2, 21.0, 13.8, 11.8, 21.8, frame, n=0.02)
    L.cut(3.0, 5.0, 21.0, 13.0, 11.0, 21.9)
    L.box(3.0, 5.0, 13.8, 13.0, 11.0, 14.6, TRAY, n=0.02)
    gold = [fresh((230, 168, 64)), fresh((214, 140, 50)), fresh((238, 184, 86))]
    for i in range(4):
        for j in range(2):
            u, v = 4.6 + 2.2 * i, 6.4 + 2.6 * j
            if i % 2 == 0:
                coxinha(L, u, v, 14.6, r=0.95)
            else:
                L.ell(u, v, 15.4, 1.3, 0.9, 0.75, gold[(i + j) % 3], n=0.05)
    glints(L, 3.0, 13.0, 11.4, 14.4, 21.0, n=2, w=0.4)
    L.put(11.4, 4.6, 14.4, 13.4, 11.4, 21.0,
          lambda U, V, Z: np.abs((V - 5.0) - (Z - 14.4) * 0.6) < 0.4, GLINT, n=0)
    cart_wheels(L, 10.6, 4.4, 11.6, r_big=3.0, u_small=4.2)
    L.box(0.6, 5.0, 11.6, 1.4, 11.0, 12.4, CHROME, n=0)
    for v in (5.4, 10.6):
        L.box(1.0, v - 0.3, 11.0, 2.6, v + 0.3, 12.4, CHROME, n=0)
    wear(m, 0.16, 6, 0.1)


@prop9("carrinho_pipoca", h=30)
def carrinho_pipoca(m, r):
    """Popcorn cart: a yellow cabinet with dark panels on a steel frame and
    casters, a glass case heaped with caramel popcorn, and a pink roof on
    four posts."""
    L = Local(m)
    rng = np.random.default_rng(71)
    frame = C((150, 154, 160))
    body = fresh((240, 178, 48), 1.0)
    L.box(3.0, 4.6, 3.0, 13.0, 11.4, 13.0, body, n=0.03)
    win = C((62, 84, 124))
    for (a, b) in ((3.8, 7.8), (8.2, 12.2)):
        L.box(a, 11.4, 4.6, b, 11.9, 10.4, win, n=0.03)
        L.box(a + 0.6, 11.4, 6.0, b - 0.6, 11.9, 8.6, fresh((236, 150, 60)), n=0.03)
    L.box(13.0, 5.4, 4.6, 13.5, 10.6, 10.4, win, n=0.03)
    L.box(13.0, 6.0, 6.0, 13.5, 10.0, 8.6, fresh((236, 150, 60)), n=0.03)
    # steel frame posts from the floor to the roof, casters
    for (a, b) in ((2.4, 4.0), (13.0, 4.0), (2.4, 11.4), (13.0, 11.4)):
        L.box(a, b, 1.6, a + 0.6, b + 0.6, 25.0, frame, n=0.02)
        wheel(L, a + 0.3, b + 0.3, 0.9, 0.9, 0.7, axis="v", hub=STEEL)
    L.box(2.4, 4.0, 13.0, 13.6, 12.0, 13.8, mul(frame, 1.1), n=0.02)
    # glass case with popcorn
    pane_frame(L, 3.0, 13.0, 4.6, 11.4, 13.8, 21.0, frame, t=0.5)
    pop = [fresh((252, 236, 192)), fresh((244, 196, 104)), fresh((232, 150, 62)), fresh((248, 216, 146))]
    pts = heap(rng, 3.6, 5.2, 12.4, 10.8, 13.8, 0.65, layers=4, jit=0.5)
    for (u, v, z) in pts:
        L.ell(u, v, z, 0.7, 0.7, 0.6, pop[int(rng.integers(len(pop)))], n=0.06)
    glints(L, 3.0, 13.0, 11.4, 14.4, 20.6, n=2, w=0.4)
    L.box(3.0, 4.6, 20.5, 13.0, 11.4, 21.0, mix(GLASS_F, WHITE, 0.3), n=0.02)
    L.cut(3.6, 5.2, 20.4, 12.4, 10.8, 21.1)
    # roof: pink with a white edge
    pink = fresh((226, 84, 112), 1.0)
    L.box(1.6, 3.4, 25.0, 14.4, 12.6, 26.0, pink, n=0.03)
    L.box(1.6, 3.4, 26.0, 14.4, 12.6, 26.5, mix(pink, WHITE, 0.6), n=0.02)
    L.box(2.6, 4.4, 26.4, 13.4, 11.6, 26.6, pink, n=0.02)
    L.box(1.6, 12.0, 24.4, 14.4, 12.6, 25.0, mix(pink, WHITE, 0.5), n=0.02)
    wear(m, 0.12, 6, 0.07)


# ======================================================================================
# PADARIA (bakery interior)
# ======================================================================================
CRUST = [fresh((222, 150, 64)), fresh((206, 128, 48)), fresh((232, 168, 80))]
STAINLESS = C((196, 200, 204))
GRANITE = C((92, 88, 86))


def roll(L, u, v, z, ang=0.0, ln=1.3, w=0.85, h=0.7, col=None, split=True):
    """Bread roll lying at (u, v, z) along angle `ang` (radians from +u):
    a golden ellipsoid (half-length ln, half-width w, half-height h) with a
    paler split along the top, like a pão francês."""
    col = np.asarray(col if col is not None else CRUST[0], float)
    ca, sa = np.cos(ang), np.sin(ang)
    zc = z + h * 0.95

    def fn(U, V, Z):
        a = (U - u) * ca + (V - v) * sa
        b = -(U - u) * sa + (V - v) * ca
        return (a / ln) ** 2 + (b / w) ** 2 + ((Z - zc) / h) ** 2 <= 1

    def cf(U, V, Z):
        a = (U - u) * ca + (V - v) * sa
        b = -(U - u) * sa + (V - v) * ca
        c = np.broadcast_to(col, (len(U), 3)).copy()
        top = Z > zc + h * 0.35
        c[top] *= 1.06
        if split:
            c[top & (np.abs(b - 0.22 * np.sin(a * 2.2)) < 0.28) & (np.abs(a) < ln * 0.78)] = \
                np.clip(col * 1.3, 0, 255)
        return c
    rr = max(ln, w) + 0.1
    L.put(u - rr, v - rr, z - 0.2, u + rr, v + rr, zc + h + 0.1, fn, cf, n=0.04)


def coxinha(L, u, v, z, r=0.95, col=None):
    """Teardrop coxinha standing on its base."""
    col = col if col is not None else fresh((208, 120, 44))
    zc = z + r

    def fn(U, V, Z):
        q = (U - u) ** 2 + (V - v) ** 2
        low = q + (Z - zc) ** 2 <= r * r
        high = (Z >= zc) & (np.sqrt(q) <= r * (1 - (Z - zc) / (1.7 * r)))
        return low | high
    L.put(u - r, v - r, z - 0.1, u + r, v + r, zc + 1.7 * r, fn, col, n=0.05)


def pastel_(L, u, v, z, ang=0.0, col=None):
    """Fried pastel: a flat half-moon with a paler crimped edge."""
    col = np.asarray(col if col is not None else fresh((234, 178, 84)), float)
    ca, sa = np.cos(ang), np.sin(ang)

    def fn(U, V, Z):
        a = (U - u) * ca + (V - v) * sa
        b = -(U - u) * sa + (V - v) * ca
        return ((a / 1.6) ** 2 + (b / 1.1) ** 2 <= 1) & (b > -0.5)

    def cf(U, V, Z):
        a = (U - u) * ca + (V - v) * sa
        b = -(U - u) * sa + (V - v) * ca
        c = np.broadcast_to(col, (len(U), 3)).copy()
        c[((a / 1.6) ** 2 + (b / 1.1) ** 2 > 0.6) | (b < -0.2)] *= 1.12
        return c
    L.put(u - 1.7, v - 1.7, z, u + 1.7, v + 1.7, z + 1.0, fn, cf, n=0.04)


def glass_case(L, u0, u1, v0, v1, z0, z1, frame, curve=True, top=True):
    """Display case: steel edges, no panes (goods stay visible) but glints;
    with `curve` the front (+v) glass bends back from the bottom front edge
    to the top, drawn as end ribs and a front rail."""
    t = 0.5
    if curve:
        vb = v1 - (v1 - v0) * 0.45            # where the curved front meets the top

        def front(Z):
            s = np.clip((Z - z0) / (z1 - z0), 0, 1)
            return vb + (v1 - vb) * np.sqrt(1 - s ** 2)
        for (a, b) in ((u0, u0 + t), (u1 - t, u1)):
            L.put(a, v0, z0, b, v1, z1, lambda U, V, Z: np.abs(V - front(Z)) < 0.45, frame, n=0.02)
            L.box(a, v0, z1 - t, b, vb, z1, frame, n=0.02)
            L.box(a, v0, z0, b, v0 + t, z1, frame, n=0.02)
        L.box(u0, v1 - t, z0, u1, v1, z0 + t, frame, n=0.02)                      # bottom rail
        L.box(u0, vb - 0.25, z1 - t, u1, vb + 0.25, z1, frame, n=0.02)              # top front rail
        if top:
            L.box(u0, v0, z1 - t, u1, v0 + t, z1, frame, n=0.02)
        # glints on the curved glass
        span = u1 - u0
        zg = z0 + (z1 - z0) * 0.55
        for k in range(2):
            a = u0 + span * (0.2 + 0.45 * k)
            L.put(u0 + t, v0, zg, u1 - t, v1, z1 - 0.6,
                  lambda U, V, Z, a=a: (np.abs(V - front(Z)) < 0.3) & (np.abs((U - a) - (Z - zg) * 0.6) < 0.3),
                  GLINT, n=0)
    else:
        pane_frame(L, u0, u1, v0, v1, z0, z1, frame, t=t)
        glints(L, u0 + t, u1 - t, v1, z0 + 0.6, z1 - 0.6, n=3, w=0.35)


@prop9("vitrine_paes", foot=(2, 1), h=24)
def vitrine_paes(m, r):
    """Bread display counter: a wooden base under a curved glass case with
    two tiers of rolls and loaves."""
    L = Local(m)
    rng = np.random.default_rng(81)
    wood = C((206, 150, 86))
    L.box(1.0, 2.0, 0, 31.0, 14.0, 8.0, planks(wood, lambda U, V, Z: U, w=3.0, seed=14, lo=0.88, hi=1.06))
    L.box(1.0, 13.4, 0, 31.0, 14.4, 1.2, mul(wood, 0.6), n=0.03)                    # kick strip
    L.box(0.6, 1.6, 8.0, 31.4, 14.4, 8.8, mix(wood, CREAM, 0.35), n=0.02)           # ledge
    L.box(1.5, 2.6, 8.8, 30.5, 3.2, 19.6, C((92, 70, 52)), n=0.03)                  # back (staff side)
    # lower tier: rows of rolls on the ledge
    for j, v in enumerate((5.0, 8.0, 11.0)):
        u = 3.4 + (j % 2) * 0.8
        while u < 29.0:
            roll(L, u, v, 8.8, ang=rng.uniform(-0.25, 0.25), col=CRUST[int(rng.integers(3))])
            u += 3.0
    # upper glass shelf with long loaves and rolls
    L.box(2.0, 3.2, 14.0, 30.0, 9.6, 14.4, mix(GLASS_F, WHITE, 0.45), n=0.01)
    for k in range(6):
        roll(L, 4.6 + k * 4.4, 5.0, 14.4, ang=0.15 * (k % 2), ln=1.9, w=0.95, h=0.8,
             col=CRUST[(k + 1) % 3])
        roll(L, 4.0 + k * 4.4, 8.0, 14.4, ang=-0.2, ln=1.3, w=0.85, h=0.7, col=CRUST[k % 3])
    glass_case(L, 1.5, 30.5, 2.6, 14.0, 8.8, 20.0, STAINLESS)
    wear(m, 0.08, 6, 0.05)


@prop9("estufa_salgados", h=26)
def estufa_salgados(m, r):
    """Heated snack display (estufa) on a steel stand: a glass box with a
    warm light, coxinhas on the top shelf and pastéis below."""
    L = Local(m)
    rng = np.random.default_rng(83)
    L.box(1.5, 3.0, 0, 14.5, 13.5, 12.0, STAINLESS, n=0.03)
    L.box(1.5, 13.0, 0, 14.5, 13.5, 1.0, mul(STAINLESS, 0.5), n=0)
    L.box(2.5, 13.4, 3.0, 13.5, 13.9, 11.0, mul(STAINLESS, 0.92), n=0.02)           # door panel
    L.box(11.6, 13.8, 5.0, 12.4, 14.3, 9.0, DARK, n=0)
    L.box(1.0, 2.5, 12.0, 15.0, 14.0, 12.8, mul(STAINLESS, 1.05), n=0.02)
    # warm interior: emissive light strip under the roof, tray floor
    L.box(2.2, 3.8, 12.8, 13.8, 12.8, 13.3, C((196, 150, 92)), n=0.02)
    L.box(2.2, 3.8, 21.6, 13.8, 12.6, 22.2, C((255, 214, 140), 1.0, 1.0), n=0, emit=True)
    for i in range(4):
        for j in range(2):
            pastel_(L, 3.8 + 2.7 * i, 6.0 + 3.6 * j, 13.3, ang=0.3 * ((i + j) % 2), col=fresh((236, 180, 86)))
    L.box(2.2, 3.8, 16.8, 13.8, 12.6, 17.2, mix(GLASS_F, WHITE, 0.4), n=0.01)       # glass shelf
    for (u, v) in [(3.6 + 2.2 * i, 6.0 + 3.2 * j) for i in range(5) for j in range(2)]:
        coxinha(L, u, v, 17.2, r=0.9)
    glass_case(L, 1.5, 14.5, 3.0, 13.5, 12.8, 22.4, STAINLESS, curve=False)
    L.box(1.2, 2.7, 22.4, 14.8, 13.8, 23.2, STAINLESS, n=0.02)                       # roof
    wear(m, 0.08, 6, 0.05)


@prop9("cesto_paes", h=20)
def cesto_paes(m, r):
    """Wooden stand with a wicker basket heaped with French rolls and a
    shelf of paper bread bags below."""
    L = Local(m)
    rng = np.random.default_rng(85)
    wood = C((190, 128, 66))
    for (a, b) in ((2.0, 3.0), (13.0, 3.0), (2.0, 12.0), (13.0, 12.0)):
        L.box(a, b, 0, a + 1.0, b + 1.0, 10.0, mul(wood, 0.85), n=0.04)
    L.box(1.6, 2.6, 3.0, 14.4, 13.4, 3.8, wood, n=0.04)                              # low shelf
    L.box(1.6, 2.6, 9.6, 14.4, 13.4, 10.4, wood, n=0.04)                             # top
    L.box(1.6, 12.6, 4.0, 14.4, 13.4, 9.6, planks(wood, lambda U, V, Z: U, w=2.6, seed=17), n=0.05)
    for k in range(3):                                                               # paper bags
        L.box(3.0 + k * 3.6, 4.0, 3.8, 5.6 + k * 3.6, 9.0, 8.8, C((236, 226, 200)), n=0.04)
    wick = C((196, 150, 84))

    def weave(U, V, Z):
        a = np.floor(np.arctan2(V - 8.0, U - 8.0) * 4).astype(int)
        b = np.floor((Z - 10.4) * 2).astype(int)
        c = np.where(((a + b) % 2 == 0)[:, None], np.asarray(wick)[None], np.asarray(mul(wick, 0.78))[None])
        return c
    L.put(1.8, 2.8, 10.4, 14.2, 13.2, 14.0,
          lambda U, V, Z: ((U - 8) / 6.2) ** 2 + ((V - 8) / 5.2) ** 2 <= (1.0 - (14.0 - Z) * 0.05) ** 2, weave,
          n=0.03)
    L.put(1.8, 2.8, 11.0, 14.2, 13.2, 14.1,
          lambda U, V, Z: ((U - 8) / 5.6) ** 2 + ((V - 8) / 4.6) ** 2 <= 1.0, None, cut=True)
    pts = heap(rng, 3.0, 4.2, 13.0, 11.8, 11.0, 1.15, layers=3, jit=0.35)
    for (u, v, z) in pts:
        if ((u - 8) / 5.8) ** 2 + ((v - 8) / 4.8) ** 2 <= 1.0:
            roll(L, u, v, z - 0.9, ang=rng.uniform(0, np.pi), ln=1.35, w=0.9, h=0.72,
                 col=CRUST[int(rng.integers(3))])
    wear(m, 0.1, 6, 0.06)


@prop9("balcao_padaria", foot=(2, 1), h=26)
def balcao_padaria(m, r):
    """Bakery service counter (customer side +y): tiled front, granite top,
    a cash register on the left and an espresso machine with cups on the
    right, a napkin holder and a sugar pourer between."""
    L = Local(m)
    rng = np.random.default_rng(87)
    tile = C((242, 236, 220))

    def tiles(U, V, Z):
        c = np.broadcast_to(np.asarray(tile, float), (len(U), 3)).copy()
        grout = ((U % 3.0) < 0.5) | ((Z % 3.0) < 0.5)
        c[grout] *= 0.86
        return c
    L.box(1.0, 3.0, 0, 31.0, 13.6, 13.0, tiles, n=0.02)
    L.box(1.0, 3.0, 0, 31.0, 13.8, 1.2, C((120, 64, 40)), n=0.03)                    # kick strip
    L.box(0.6, 2.4, 13.0, 31.4, 14.4, 14.0, GRANITE, n=0.08)                          # granite top
    # cash register
    beige = C((214, 206, 186))
    L.box(3.0, 5.0, 14.0, 10.0, 11.0, 15.8, mul(beige, 0.9), n=0.03)                  # drawer
    L.put(3.0, 5.0, 15.8, 10.0, 11.0, 18.6, lambda U, V, Z: Z <= 18.6 - (V - 5.0) * 0.45, beige, n=0.03)
    for (a, b) in [(3.6 + 1.1 * i, 7.6 + 1.0 * j) for i in range(6) for j in range(3)]:
        L.box(a, b, 14.0, a + 0.6, b + 0.6, 19.0,
              C((60, 60, 64)) if (int(a) + int(b)) % 4 else C((200, 60, 40)), n=0, paint=True)
    L.box(6.0, 5.4, 18.0, 7.0, 6.4, 22.0, mul(beige, 0.8), n=0.02)                   # display post
    L.box(4.6, 5.0, 22.0, 8.4, 6.8, 24.2, C((60, 62, 66)), n=0.02)
    L.box(5.0, 6.6, 22.4, 8.0, 7.1, 23.8, C((120, 200, 120), 1.0, 1.0), n=0, emit=True)
    # napkin holder and sugar pourer
    L.box(13.0, 9.0, 14.0, 15.0, 10.6, 16.4, STAINLESS, n=0.02)
    L.box(13.4, 8.6, 14.4, 14.6, 11.0, 16.2, WHITE, n=0.02)
    L.cyl(17.2, 9.8, 0.85, 14.0, 16.6, mix(G_CLEAR, WHITE, 0.4), n=0.02)
    L.cyl(17.2, 9.8, 0.6, 16.6, 17.4, STAINLESS, n=0)
    # espresso machine
    L.box(20.0, 4.0, 14.0, 29.6, 10.6, 21.6, STAINLESS, n=0.03)
    L.box(20.0, 10.4, 14.0, 29.6, 10.9, 15.0, mul(STAINLESS, 0.6), n=0)             # drip tray
    L.box(20.4, 10.4, 17.4, 29.2, 10.9, 21.2, C((178, 40, 34)), n=0.03)             # front panel
    for u in (22.6, 27.0):
        L.cyl(u, 10.9, 0.7, 16.2, 17.6, CHROME, n=0)                                  # group heads
        L.box(u - 0.3, 10.8, 16.4, u + 0.3, 13.4, 17.0, DARK, n=0)                    # handles
        L.cyl(u, 11.6, 0.65, 15.0, 16.2, WHITE, n=0.02)                               # cup
    L.box(20.0, 4.0, 21.6, 29.6, 10.6, 22.2, mul(STAINLESS, 0.85), n=0.02)
    for (u, v) in ((21.4, 5.4), (23.0, 5.4), (24.6, 5.6), (21.6, 7.2), (23.4, 7.4)):
        L.cyl(u, v, 0.6, 22.2, 23.4, WHITE, n=0.02)                                   # cups warming
    L.seg((29.4, 9.8, 19.0), (30.2, 11.2, 15.8), 0.3, CHROME)                        # steam wand
    wear(m, 0.08, 6, 0.05)


# ======================================================================================
# BOTECO (bar)
# ======================================================================================
DARKWOOD = C((112, 62, 30))


def copo(L, u, v, z, beer=True):
    """Copo americano: a small ribbed glass, half full of beer."""
    L.cyl(u, v, 0.6, z, z + 1.6, mix(G_CLEAR, WHITE, 0.3), n=0.02)
    if beer:
        L.cyl(u, v, 0.62, z + 0.2, z + 1.1, fresh((236, 176, 40)), n=0.02, paint=True)
        L.cyl(u, v, 0.62, z + 1.1, z + 1.6, C((246, 242, 230)), n=0.02, paint=True)


@prop9("balcao_boteco", foot=(2, 1), h=24)
def balcao_boteco(m, r):
    """Bar counter (customer side +y): dark plank front with a foot rail,
    a worn wooden top with bottles of cachaça, glasses of beer, a jar of
    pink pickled eggs and a glass dome of torresmo."""
    L = Local(m)
    rng = np.random.default_rng(91)
    L.box(1.0, 3.0, 0, 31.0, 12.6, 13.4, planks(DARKWOOD, lambda U, V, Z: U, w=2.2, seed=19))
    L.box(0.6, 2.4, 13.4, 31.4, 13.6, 14.6, planks(C((176, 112, 56)), lambda U, V, Z: U, w=6.0, seed=20,
                                                    seam=0.8))
    L.box(1.0, 12.6, 1.6, 31.0, 13.6, 2.4, CHROME, n=0)                              # foot rail
    for u in (3.0, 16.0, 29.0):
        L.box(u - 0.3, 12.4, 0.8, u + 0.3, 13.4, 2.0, CHROME, n=0)
    # bottles at the back edge, glasses at the front
    bottle_row(L, rng, 3.25, 9.75, 4.25, 14.6, h=6.0, step=1.5, fill=1.0,
               cols=[G_CLEAR, G_AMBER, G_GREEN, G_CLEAR, G_BROWN])
    for (u, v) in ((12.4, 10.4), (14.2, 11.0), (21.2, 10.6), (27.0, 11.0)):
        copo(L, u, v, 14.6)
    bottle(L, 16.25, 9.75, 14.6, G_BROWN, h=6.6, r=0.9, cap=CAPS[0], label=LABELS[2])
    # jar of pink pickled eggs
    L.cyl(22.0, 6.0, 1.6, 14.6, 19.0, mix(G_CLEAR, WHITE, 0.25), n=0.02)
    for (du, dv, dz) in ((-0.6, 0.5, 15.4), (0.6, 0.6, 15.6), (0.0, 0.8, 16.8), (-0.5, 0.7, 17.9), (0.7, 0.4, 17.8)):
        L.ell(22.0 + du, 6.0 + dv, dz, 0.8, 0.8, 0.95, fresh((226, 120, 150)), n=0.03)
    L.cyl(22.0, 6.0, 1.7, 19.0, 19.8, C((200, 40, 34)), n=0.02)
    # glass dome with torresmo
    L.cyl(27.4, 6.4, 2.4, 14.6, 15.0, WHITE, n=0.02)
    pts = heap(rng, 25.4, 4.4, 29.4, 8.4, 15.0, 0.6, layers=2)
    balls(L, rng, pts, 0.6, [fresh((200, 140, 70)), fresh((222, 170, 90))], squash=0.7)
    L.put(24.8, 3.8, 15.0, 30.0, 9.0, 18.8,
          lambda U, V, Z: np.abs(np.sqrt((U - 27.4) ** 2 + (V - 6.4) ** 2 + (Z - 15.0) ** 2) - 2.5) < 0.3,
          lambda U, V, Z: np.where(((U - 27.4) * 0.6 - (Z - 15) * 0.8 > 0.9)[:, None],
                                   np.asarray(GLINT)[None], np.asarray(mix(GLASS_F, WHITE, 0.5))[None]),
          n=0)
    L.put(24.8, 3.8, 15.0, 30.0, 9.0, 18.8,
          lambda U, V, Z: (((U - 27.4) * 0.6 - (Z - 15) * 0.8) <= 0.9)
          & (ihash(np.floor(U * 2).astype(np.int64), np.floor(Z * 2).astype(np.int64), seed=3) < 0.75),
          None, cut=True)
    L.cyl(27.4, 6.4, 0.5, 17.4, 18.6, mix(GLASS_F, WHITE, 0.5), n=0)
    wear(m, 0.16, 8, 0.1)


@prop9("prateleira_garrafas", foot=(2, 1), h=38)
def prateleira_garrafas(m, r):
    """Wall shelf of bottles (back against the wall at -y): three plank
    shelves on brackets, full of cachaça, whisky, wine and soda bottles."""
    L = Local(m)
    rng = np.random.default_rng(93)
    wood = C((150, 90, 44))
    L.box(1.0, 1.0, 6.0, 31.0, 1.8, 36.0, planks(mul(wood, 0.7), lambda U, V, Z: Z, w=3.0, seed=21))
    for u in (1.0, 30.2):
        L.box(u, 1.0, 6.0, u + 0.8, 6.2, 36.0, mul(wood, 0.8), n=0.04)
    for z in (12.0, 20.4, 28.8):
        L.box(1.0, 1.8, z - 1.0, 31.0, 6.2, z, wood, n=0.04)
        L.box(1.0, 5.8, z - 1.4, 31.0, 6.2, z - 1.0, mul(wood, 0.8), n=0.03)
        for u in (6.0, 16.0, 26.0):
            L.seg((u, 1.8, z - 3.6), (u, 5.0, z - 1.0), 0.35, DARK)
        u = 2.75 + rng.uniform(0, 0.5)
        while u < 29.6:
            if rng.random() < 0.9:
                col = (BOTTLES + [G_CLEAR, G_AMBER])[int(rng.integers(len(BOTTLES) + 2))]
                bottle(L, u, 4.25, z, col, h=rng.uniform(5.6, 7.0), r=0.72,
                       cap=CAPS[int(rng.integers(len(CAPS)))],
                       label=LABELS[int(rng.integers(len(LABELS)))] if rng.random() < 0.6 else None)
            u += 2.0
    L.box(0.6, 0.8, 36.0, 31.4, 6.6, 36.8, wood, n=0.04)                              # top board
    wear(m, 0.12, 8, 0.08)


def plastic_set(m, col, table_r=5.2):
    """Plastic bar table with four armchairs pulled out around it."""
    L = Local(m)
    for (cx, cy, f) in ((8.0, -0.6, (0, 1)), (8.0, 16.6, (0, -1)), (-0.6, 8.0, (1, 0)), (16.6, 8.0, (-1, 0))):
        chair(m, cx, cy, f, col)
    round_table(m, 8.0, 8.0, table_r, col, z=11.6)
    return L


@prop9("mesa_plastico", rot=1, h=20, pad=5)
def mesa_plastico(m, r):
    """Round yellow plastic bar table with four yellow armchairs (the
    table takes one tile; the chairs stand out over its edges)."""
    plastic_set(m, C((255, 210, 40), 1.0, 1.0))
    L = Local(m)
    bottle(L, 8.25, 7.25, 12.0, G_BROWN, h=6.6, r=0.9, cap=CAPS[0], label=LABELS[0])
    copo(L, 6.4, 9.2, 12.0)
    copo(L, 9.8, 9.6, 12.0)
    wear(m, 0.08, 4, 0.05)


@prop9("mesa_plastico_vermelha", rot=1, h=20, pad=5)
def mesa_plastico_vermelha(m, r):
    """Red plastic bar table with four red armchairs."""
    plastic_set(m, C((224, 44, 36), 1.0, 1.0))
    L = Local(m)
    bottle(L, 7.75, 8.25, 12.0, G_GREEN, h=6.6, r=0.9, cap=CAPS[2], label=LABELS[3])
    copo(L, 9.6, 6.6, 12.0)
    wear(m, 0.08, 4, 0.05)


@prop9("cadeira_plastico", h=16)
def cadeira_plastico(m, r):
    """A single yellow plastic armchair (facing the front)."""
    chair(m, 8.0, 8.0, (0, 1), C((255, 210, 40), 1.0, 1.0))
    wear(m, 0.06, 4, 0.04)


@prop9("banqueta", rot=1, h=14)
def banqueta(m, r):
    """Bar stool: chrome legs with a foot ring and a round red vinyl seat."""
    L = Local(m)
    for (su, sv) in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
        L.seg((8 + su * 1.1, 8 + sv * 1.1, 11.4), (8 + su * 2.2, 8 + sv * 2.2, 0.3), 0.35, CHROME, n=0.02)
    L.ring(8.0, 8.0, 1.2, 1.8, 4.0, 4.6, CHROME, n=0)
    L.cyl(8.0, 8.0, 1.6, 11.2, 11.8, STEEL_D, n=0.02)
    L.put(5.4, 5.4, 11.8, 10.6, 10.6, 13.4,
          lambda U, V, Z: (U - 8) ** 2 + (V - 8) ** 2 <= (2.6 - np.maximum(Z - 12.8, 0) * 0.9) ** 2,
          C((200, 40, 36), 1.0, 1.0), n=0.04)
    wear(m, 0.06, 4, 0.04)


def beer_crate(L, rng, u0, v0, z0, col, cap_cols, bottle_col=G_BROWN, nu=6, nv=4, full=True):
    """Plastic beer crate (24 bottles, 0.46 x 0.31 x 0.30 m) with the necks
    and caps showing through its top grid."""
    u1, v1 = u0 + 7.4, v0 + 5.0
    h = 4.8
    L.box(u0, v0, z0, u1, v1, z0 + h, col, n=0.04)
    L.cut(u0 + 0.5, v0 + 0.5, z0 + 0.6, u1 - 0.5, v1 - 0.5, z0 + h + 0.1)
    dk = mul(col, 0.45)
    for zz in (z0 + 1.2, z0 + 3.0):                                                    # side windows
        for k in range(3):
            a = u0 + 0.9 + k * 2.1
            L.box(a, v0 - 0.1, zz, a + 1.4, v1 + 0.1, zz + 1.0, dk, n=0, paint=True)
        L.box(u0 - 0.1, v0 + 1.2, zz, u1 + 0.1, v1 - 1.2, zz + 1.0, dk, n=0, paint=True)
    L.box(u0 + 2.2, v0 - 0.1, z0 + h - 1.0, u1 - 2.2, v1 + 0.1, z0 + h - 0.5, dk, n=0, paint=True)
    L.box(u0, v0, z0 + 0.6, u1, v1, z0 + 1.1, mul(col, 0.9), n=0.02)                 # floor
    if full:
        for i in range(nu):
            for j in range(nv):
                u = u0 + 0.75 + i * 1.2 + 0.25
                v = v0 + 0.75 + j * 1.15 + 0.25
                if rng.random() < 0.92:
                    L.cyl(u, v, 0.45, z0 + 1.0, z0 + h + 0.5, bottle_col, n=0.03)
                    L.cyl(u, v, 0.5, z0 + h + 0.4, z0 + h + 0.9, cap_cols[int(rng.integers(len(cap_cols)))], n=0)
    # grid of dividers across the top
    for i in range(1, nu):
        a = u0 + 0.5 + i * 1.2 + 0.25 - 0.25
        L.box(a, v0 + 0.5, z0 + h - 0.6, a + 0.5, v1 - 0.5, z0 + h, mul(col, 0.85), n=0)
    return u1, v1


@prop9("engradado_cerveja", rot=1, h=22)
def engradado_cerveja(m, r):
    """Two stacks of red plastic beer crates full of brown bottles with
    golden caps (one stack of two, one of three behind it)."""
    L = Local(m)
    rng = np.random.default_rng(95)
    red = C((214, 44, 34), 1.0, 1.0)
    caps = [C((214, 180, 70)), C((226, 196, 90)), C((190, 160, 60))]
    for z in (0.0, 4.8):
        beer_crate(L, rng, 1.0, 9.8, z, red, caps)
    for z in (0.0, 4.8, 9.6):
        beer_crate(L, rng, 7.6, 2.0, z, red, caps)
    wear(m, 0.1, 6, 0.06)


@prop9("engradado_amarelo", rot=1, h=16)
def engradado_amarelo(m, r):
    """Yellow plastic crates of soda bottles: one stack of two and one
    crate on the floor beside it."""
    L = Local(m)
    rng = np.random.default_rng(97)
    yel = C((246, 196, 30), 1.0, 1.0)
    caps = [C((200, 40, 34)), C((60, 130, 60)), C((230, 230, 226)), C((60, 90, 170))]
    beer_crate(L, rng, 1.2, 2.0, 0.0, yel, caps, bottle_col=G_GREEN)
    beer_crate(L, rng, 1.2, 2.0, 4.8, yel, caps, bottle_col=G_GREEN)
    beer_crate(L, rng, 7.4, 9.4, 0.0, yel, caps, bottle_col=G_AMBER)
    wear(m, 0.1, 6, 0.06)


def keg(L, u, v, r=3.1, h=8.6):
    """Steel beer keg: two rolling rings, a dished top with handle holes in
    its chime and a black coupler."""
    steel = C((196, 200, 204))
    L.cyl(u, v, r, 0, h, steel, n=0.012)
    for z in (1.2, h - 2.0):
        L.cyl(u, v, r + 0.3, z, z + 0.8, mul(steel, 0.66), n=0.01)                  # rolling rings
    L.ring(u, v, r - 0.5, r, h, h + 1.0, mul(steel, 1.05), n=0.01)                  # chime
    L.cyl(u, v, r - 0.5, h - 0.4, h + 0.2, mul(steel, 0.8), n=0.01)
    L.cyl(u, v, 0.9, h, h + 1.2, C((40, 40, 42)), n=0)
    L.box(u - 0.25, v - 0.25, h + 1.2, u + 0.25, v + 1.6, h + 1.7, C((190, 40, 34)), n=0)


@prop9("barril_chope", rot=1, h=12)
def barril_chope(m, r):
    """Two steel draught-beer kegs standing side by side."""
    L = Local(m)
    keg(L, 4.6, 10.2)
    keg(L, 11.0, 5.4)
    wear(m, 0.12, 6, 0.08)


@prop9("geladeira_bebidas", h=34)
def geladeira_bebidas(m, r):
    """Red drinks fridge with two glass doors (no brand), its back against
    the wall: lit shelves of bottles and cans behind the glass."""
    L = Local(m)
    rng = np.random.default_rng(99)
    red = C((206, 36, 30), 1.0, 0.98)
    L.box(0.6, 1.0, 0, 15.4, 10.8, 31.0, red, n=0.03)
    L.box(0.6, 1.0, 31.0, 15.4, 10.8, 31.6, mul(red, 0.85), n=0.02)
    L.box(1.0, 10.4, 26.6, 15.0, 11.0, 30.4, mix(red, WHITE, 0.15), n=0.02)          # header panel
    L.box(2.0, 10.6, 27.8, 14.0, 11.1, 29.2, C((240, 236, 226)), n=0.01)             # plain white band
    L.box(0.6, 10.2, 0, 15.4, 11.0, 2.6, C((44, 40, 40)), n=0.02)                    # grille
    for k in range(7):
        L.box(1.6 + k * 2.0, 10.8, 0.8, 2.6 + k * 2.0, 11.2, 1.8, C((20, 20, 20)), n=0, paint=False)
    cans = [C((200, 40, 34)), C((240, 190, 40)), C((60, 130, 200)), C((60, 150, 70)), C((236, 120, 40))]
    for (u0, u1) in ((1.0, 7.8), (8.2, 15.0)):
        # shallow lit recess behind the glass: shelves of bottles and cans
        L.cut(u0 + 0.9, 7.4, 3.4, u1 - 0.9, 11.0, 26.0)
        L.box(u0 + 0.9, 7.4, 3.4, u1 - 0.9, 8.0, 26.0, C((214, 228, 236), 1.0, 1.0), n=0, emit=True)
        for z in (3.4, 9.0, 14.6, 20.2):
            L.box(u0 + 0.9, 8.0, z, u1 - 0.9, 10.6, z + 0.5, C((226, 230, 232)), n=0.01)
            u = u0 + 1.75
            while u < u1 - 1.2:
                if rng.random() < 0.5:
                    bottle(L, u, 9.25, z + 0.5, BOTTLES[int(rng.integers(len(BOTTLES)))], h=4.4, r=0.7,
                           cap=CAPS[int(rng.integers(len(CAPS)))], label=LABELS[int(rng.integers(len(LABELS)))])
                else:
                    cc = cans[int(rng.integers(len(cans)))]
                    L.cyl(u, 9.25, 0.72, z + 0.5, z + 2.7, cc, n=0.03)
                    L.cyl(u, 9.25, 0.5, z + 2.7, z + 3.0, CHROME, n=0)
                    L.cyl(u, 9.25, 0.74, z + 1.2, z + 1.9, mix(cc, WHITE, 0.6), n=0, paint=True)
                u += 1.5
        # one short glint on each glass door
        L.put(u0 + 0.9, 10.5, 17.0, u1 - 0.9, 11.0, 25.0,
              lambda U, V, Z, a=u0: np.abs((U - a - 1.6) - (Z - 17.0) * 0.4) < 0.3, GLINT, n=0)
        L.box(u1 - 1.8, 10.8, 10.0, u1 - 1.2, 11.6, 20.0, CHROME, n=0)                # handle
    wear(m, 0.12, 8, 0.08)


@prop9("mesa_sinuca", foot=(2, 1), h=18)
def mesa_sinuca(m, r):
    """Pool table: green cloth, dark wood rails with six pockets, turned
    legs, a rack of coloured balls, the cue ball and a cue."""
    L = Local(m)
    rng = np.random.default_rng(101)
    wood = C((110, 58, 28))
    cloth = C((40, 128, 70), 0.95, 0.95)
    for u in (3.0, 16.0, 29.0):
        for v in (3.6, 12.4):
            L.cyl(u, v, 1.3, 0, 10.0, wood, n=0.04)
            L.cyl(u, v, 1.7, 0, 1.2, mul(wood, 0.8), n=0.03)
    L.box(1.0, 1.6, 9.6, 31.0, 14.4, 12.2, planks(wood, lambda U, V, Z: U, w=8.0, seed=23), n=0.04)
    L.box(1.0, 1.6, 12.2, 31.0, 14.4, 13.8, wood, n=0.04)                             # rails
    L.cut(2.6, 3.2, 12.2, 29.4, 12.8, 14.0)
    L.box(2.6, 3.2, 11.6, 29.4, 12.8, 12.6, cloth, n=0.03)
    for (u, v) in ((2.9, 3.5), (16.0, 3.1), (29.1, 3.5), (2.9, 12.5), (16.0, 12.9), (29.1, 12.5)):
        L.cyl(u, v, 1.0, 11.6, 14.0, C((20, 18, 16)), n=0)                             # pockets
    for (u, v) in ((16.0, 1.6), (16.0, 14.4)):
        L.box(u - 0.4, v - 0.01, 12.4, u + 0.4, v + 0.01, 13.6, C((200, 190, 140)), n=0, paint=True)
    # rack of balls and the cue ball
    cols = [C((236, 196, 40)), C((40, 80, 180)), C((200, 40, 34)), C((110, 40, 140)), C((236, 120, 30)),
            C((30, 120, 60)), C((130, 40, 30)), C((20, 20, 20)), C((236, 196, 40)), C((40, 80, 180))]
    k = 0
    for row in range(4):
        for j in range(row + 1):
            u = 21.0 + row * 1.15
            v = 8.0 + (j - row / 2) * 1.3
            L.ell(u, v, 13.2, 0.62, 0.62, 0.62, cols[k % len(cols)], n=0.02)
            k += 1
    L.ell(8.6, 8.4, 13.2, 0.62, 0.62, 0.62, C((246, 244, 236)), n=0.01)
    L.seg((5.0, 4.6, 14.0), (24.0, 13.6, 14.0), 0.32, C((214, 170, 110)), r1=0.22)  # cue
    L.seg((3.6, 3.9, 14.0), (8.6, 6.3, 14.0), 0.42, C((60, 34, 20)))
    L.box(27.0, 14.2, 13.0, 29.0, 14.6, 13.6, C((60, 120, 200)), n=0)                # chalk
    wear(m, 0.1, 6, 0.06)


# ======================================================================================
# STOREFRONT SIGNS (outside, against the front wall; the wall is on the tile edge at -y)
# ======================================================================================
def shop_awning(L, u0, u1, v_wall, v_out, z_wall, z_out, cols, w, scallop_depth=1.8, period=2.8,
                seam=None):
    """Fixed shop awning: a slab sloping from the wall (v_wall, z_wall) out
    to (v_out, z_out), striped across u (stripes w wide, cycling cols) or
    one colour with darker seams, and a scalloped valance along the outer
    edge."""
    cs = np.asarray(cols, float)
    slope = (z_wall - z_out) / (v_out - v_wall)

    def top(V):
        return z_wall - (V - v_wall) * slope

    def col(U, V, Z):
        k = np.floor((U - u0) / w).astype(int) % len(cs)
        c = cs[k].copy()
        if seam is not None:
            c[((U - u0) % w) < 0.5] *= seam
        return c
    L.put(u0, v_wall, z_out - 1.0, u1, v_out, z_wall + 0.1,
          lambda U, V, Z: (Z <= top(V)) & (Z > top(V) - 0.9), col, n=0.025)

    def val(U, V, Z):
        ph = ((U - u0) / period) % 1.0
        return Z > z_out - 0.9 - scallop_depth * (0.35 + 0.65 * np.sin(ph * np.pi))
    L.put(u0, v_out - 0.6, z_out - 0.9 - scallop_depth - 0.1, u1, v_out, z_out + 0.2, val,
          lambda U, V, Z: col(U, V, Z) * 0.88, n=0.025)


def sign_board(L, u0, u1, v0, v1, z0, z1, frame, panel, border=1.0):
    L.box(u0, v0, z0, u1, v1, z1, frame, n=0.03)
    L.box(u0 + border, v1 - 0.5, z0 + border, u1 - border, v1 + 0.5, z1 - border, panel, n=0.02)
    for u in (u0 + 2.0, u1 - 2.5):                                                     # wall brackets
        L.box(u, 1.0, z0 + 1.0, u + 0.5, v0 + 0.01, z0 + 2.0, C((70, 66, 60)), n=0)


@prop9("toldo_padaria", foot=(2, 1), h=46)
def toldo_padaria(m, r):
    """PADARIA storefront sign: a dark wooden board with a cream panel and
    dark red lettering above a terracotta awning with a scalloped edge.
    Mounted on the front wall (the wall runs along the tiles' -y edge)."""
    L = Local(m)
    wood = C((116, 64, 30))
    sign_board(L, 2.0, 30.0, 1.0, 2.4, 36.2, 44.6, wood, C((242, 228, 200)))
    paint_text(L, "PADARIA", 16.0, 2.9, 43.2, C((150, 30, 24), 1.0, 1.0), font=FONT_L)
    terra = C((204, 72, 50), 1.0, 0.98)
    shop_awning(L, 1.0, 31.0, 1.0, 10.6, 35.8, 31.2, [terra, mul(terra, 0.92)], 2.8, seam=0.8)
    wear(m, 0.1, 8, 0.06)


@prop9("toldo_boteco", foot=(2, 1), h=46)
def toldo_boteco(m, r):
    """BOTECO storefront sign: a red board with white lettering and a beer
    mug icon above a pink and white striped awning with a scalloped edge.
    Mounted on the front wall (the wall runs along the tiles' -y edge)."""
    L = Local(m)
    wood = C((120, 66, 32))
    sign_board(L, 2.0, 30.0, 1.0, 2.4, 36.2, 44.6, wood, C((170, 30, 28), 1.0, 1.0))
    bm = text_bitmap("BOTECO", font=FONT_L)
    tw = bm.shape[1] * 0.5
    total = tw + 1.0 + len(MUG[0]) * 0.5
    u0 = np.floor((16.0 - total / 2) * 2) / 2
    paint_bitmap(L, bm, u0, 2.9, 43.2, C((248, 244, 236), 1.0, 1.0))
    mu = u0 + tw + 1.0
    cols = {"w": C((250, 248, 240), 1.0, 1.0), "y": C((246, 190, 40), 1.0, 1.0), "g": C((210, 214, 210), 1.0, 1.0)}
    for key, col in cols.items():
        bmk = np.array([[ch == key for ch in row] for row in MUG])
        paint_bitmap(L, bmk, mu, 2.9, 43.2, col)
    pink = C((218, 62, 142), 1.0, 0.98)
    shop_awning(L, 1.0, 31.0, 1.0, 10.6, 35.8, 31.2, [pink, C((246, 238, 240), 1.0, 1.0)], 2.5)
    wear(m, 0.1, 8, 0.06)
