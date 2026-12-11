"""Shared toolkit for gen_env.py (DEAD CITY environment art).

Contents: deterministic hashing / value noise, the muted project palette and
OKLab nearest-colour quantiser, a small voxel model builder, the isometric
voxel renderer and a shelf atlas packer.

Projection (docs/game/asset-contract.md section 1):
    world (x, y, z) metres -> sx = 32 (x - y), sy = 16 (x + y) - 32 z
Voxels are 1/16 m, so voxel corner (i, j, k) lands exactly on the integer
pixel corner (2 (i - j), (i + j) - 2 k).  A voxel's visible faces therefore
always cover the same 4-pixel stencils (see FACES), and a 16x16 voxel slab
covers exactly the pixels of a 64x32 floor diamond.

HD art (v0.6): builders still speak world voxels (1/16 m), but a Model
samples every voxel as R x R x R cells of 1/(16 R) m and the renderer puts
each cell on the same 4-texel stencils of the HD texel grid (HD texels per
logical px, R = HD). Shapes, edges and noise are therefore twice as fine,
while sprites, anchors and frames keep their logical size: render() returns
HD texels with anchors and sizes that are multiples of HD.
"""
import numpy as np

VPM = 16  # voxels per metre
HD = 2    # texels per logical pixel in the saved art (assets/sprites/hd.json)
R = HD    # model cells per voxel side (a cell face = one 4-texel stencil)

# --------------------------------------------------------------------------
# hashing and noise
# --------------------------------------------------------------------------
_M32 = np.uint64(0xFFFFFFFF)


def ihash(*coords, seed=0):
    """Deterministic hash of integer arrays -> float64 in [0, 1)."""
    out = np.uint64((seed * 0x9E3779B1 + 0x7F4A7C15) & 0xFFFFFFFF)
    for a in coords:
        a = np.asarray(a).astype(np.int64).astype(np.uint64) & _M32
        h = out ^ ((a * np.uint64(0x27D4EB2D)) & _M32)
        h = ((h ^ (h >> np.uint64(15))) * np.uint64(0x2C1B3C6D)) & _M32
        h = ((h ^ (h >> np.uint64(12))) * np.uint64(0x297A2D39)) & _M32
        out = h ^ (h >> np.uint64(15))
    return np.asarray(out).astype(np.float64) / 4294967296.0


def _sstep(t):
    return t * t * (3.0 - 2.0 * t)


def vnoise2(x, y, freq, seed, period=None):
    """2D value noise in [0,1). With `period` the lattice wraps (seamless)."""
    gx = np.asarray(x, np.float64) * freq
    gy = np.asarray(y, np.float64) * freq
    x0 = np.floor(gx)
    y0 = np.floor(gy)
    fx = _sstep(gx - x0)
    fy = _sstep(gy - y0)
    x0 = x0.astype(np.int64)
    y0 = y0.astype(np.int64)

    def h(a, b):
        if period:
            a = np.mod(a, period)
            b = np.mod(b, period)
        return ihash(a, b, seed=seed)

    a = h(x0, y0) + (h(x0 + 1, y0) - h(x0, y0)) * fx
    b = h(x0, y0 + 1) + (h(x0 + 1, y0 + 1) - h(x0, y0 + 1)) * fx
    return a + (b - a) * fy


def vnoise2a(x, y, fx, fy, seed):
    """Anisotropic value noise, periodic over 1.0 in x (fx cells) and y (fy cells)."""
    gx = np.asarray(x, np.float64) * fx
    gy = np.asarray(y, np.float64) * fy
    x0 = np.floor(gx)
    y0 = np.floor(gy)
    tx = _sstep(gx - x0)
    ty = _sstep(gy - y0)
    x0 = x0.astype(np.int64)
    y0 = y0.astype(np.int64)

    def h(a, b):
        return ihash(np.mod(a, fx), np.mod(b, fy), seed=seed)

    a = h(x0, y0) + (h(x0 + 1, y0) - h(x0, y0)) * tx
    b = h(x0, y0 + 1) + (h(x0 + 1, y0 + 1) - h(x0, y0 + 1)) * tx
    return a + (b - a) * ty


def fbm2(x, y, freq, octaves, seed, periodic=True, gain=0.5):
    """Fractal value noise, normalised to [0,1]. Periodic over 1.0 if asked
    (freq must then be an integer)."""
    tot = 0.0
    amp = 1.0
    norm = 0.0
    f = freq
    for o in range(octaves):
        tot = tot + amp * vnoise2(x, y, f, seed + 101 * o, period=int(f) if periodic else None)
        norm += amp
        amp *= gain
        f *= 2
    return tot / norm


def vnoise3(x, y, z, freq, seed):
    gx = np.asarray(x, np.float64) * freq
    gy = np.asarray(y, np.float64) * freq
    gz = np.asarray(z, np.float64) * freq
    x0, y0, z0 = np.floor(gx), np.floor(gy), np.floor(gz)
    fx, fy, fz = _sstep(gx - x0), _sstep(gy - y0), _sstep(gz - z0)
    x0, y0, z0 = x0.astype(np.int64), y0.astype(np.int64), z0.astype(np.int64)
    out = 0.0
    for dx in (0, 1):
        wx = fx if dx else 1 - fx
        for dy in (0, 1):
            wy = fy if dy else 1 - fy
            for dz in (0, 1):
                wz = fz if dz else 1 - fz
                out = out + wx * wy * wz * ihash(x0 + dx, y0 + dy, z0 + dz, seed=seed)
    return out


def fbm3(x, y, z, freq, octaves, seed, gain=0.5):
    tot, amp, norm, f = 0.0, 1.0, 0.0, freq
    for o in range(octaves):
        tot = tot + amp * vnoise3(x, y, z, f, seed + 37 * o)
        norm += amp
        amp *= gain
        f *= 2
    return tot / norm


def smooth(a, lo, hi):
    t = np.clip((np.asarray(a, np.float64) - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# --------------------------------------------------------------------------
# palette (muted post-apocalyptic ramps) + OKLab quantiser
# --------------------------------------------------------------------------
def _ramp(keys, n):
    keys = np.array(keys, np.float64)
    out = []
    for s in range(n):
        t = s / (n - 1) * (len(keys) - 1)
        i = min(int(t), len(keys) - 2)
        out.append(keys[i] + (keys[i + 1] - keys[i]) * (t - i))
    return out


_RAMPS = [
    ([(12, 11, 12), (40, 38, 38), (82, 78, 74), (150, 144, 134), (214, 208, 194)], 14),  # neutral
    ([(18, 22, 28), (46, 54, 62), (88, 98, 106), (168, 176, 180)], 11),  # slate
    ([(22, 15, 12), (60, 42, 30), (104, 74, 50), (168, 132, 94)], 12),  # wood brown
    ([(48, 41, 32), (104, 92, 72), (154, 140, 112), (214, 202, 172)], 10),  # tan / beige
    ([(24, 28, 16), (60, 66, 36), (98, 102, 58), (166, 164, 110)], 10),  # olive
    ([(14, 22, 14), (34, 50, 28), (62, 86, 44), (128, 150, 88)], 10),  # leaf green
    ([(34, 18, 12), (84, 46, 26), (136, 78, 42), (206, 146, 92)], 10),  # rust / orange
    ([(30, 13, 13), (76, 30, 26), (126, 56, 46), (196, 124, 106)], 10),  # faded red / brick
    ([(16, 20, 32), (36, 46, 66), (66, 82, 108), (150, 166, 184)], 10),  # faded blue
    ([(14, 26, 30), (34, 58, 64), (66, 98, 102), (164, 196, 190)], 9),  # teal / glass
    ([(46, 36, 16), (100, 82, 38), (152, 126, 60), (216, 194, 122)], 9),  # ochre
    ([(22, 4, 6), (58, 8, 10), (96, 16, 16), (148, 38, 32)], 7),  # blood
    ([(26, 22, 32), (54, 46, 62), (90, 78, 98), (160, 146, 164)], 8),  # dusk purple-grey
    ([(98, 94, 82), (150, 144, 126), (196, 190, 170), (234, 228, 210)], 7),  # cream / old paint
    ([(28, 40, 34), (58, 76, 64), (96, 120, 100), (168, 186, 164)], 8),  # faded green paint
    ([(110, 36, 12), (180, 70, 18), (226, 120, 34), (246, 180, 70), (255, 226, 140), (255, 248, 214)], 8),  # fire
    ([(150, 30, 24), (206, 52, 36), (60, 90, 190), (120, 160, 236)], 4),  # signal (police)
    ([(250, 236, 196), (255, 214, 150), (238, 196, 120)], 3),  # warm lamp light
]
PALETTE = np.clip(np.rint(np.concatenate([np.array(_ramp(k, n)) for k, n in _RAMPS])), 0, 255).astype(np.uint8)
PALETTE = np.unique(PALETTE, axis=0)


def _oklab(rgb):
    c = np.asarray(rgb, np.float64) / 255.0
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    m1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                   [0.2119034982, 0.6806995451, 0.1073969566],
                   [0.0883024619, 0.2817188376, 0.6299787005]])
    m2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                   [1.9779984951, -2.4285922050, 0.4505937099],
                   [0.0259040371, 0.7827717662, -0.8086757660]])
    return np.cbrt(lin @ m1.T) @ m2.T


_PAL_LAB = _oklab(PALETTE) * np.array([1.0, 1.7, 1.7])
_LUT = np.full(1 << 24, -1, np.int16)


def quantize(rgb):
    """Map float/uint RGB (..., 3) to the nearest palette colour (OKLab,
    chroma weighted so hue survives shading)."""
    q = np.clip(np.rint(rgb), 0, 255).astype(np.int64)
    key = (q[..., 0] << 16) | (q[..., 1] << 8) | q[..., 2]
    flat = key.ravel()
    idx = _LUT[flat]
    miss = np.unique(flat[idx < 0])
    if len(miss):
        cols = np.stack([(miss >> 16) & 255, (miss >> 8) & 255, miss & 255], -1)
        lab = _oklab(cols) * np.array([1.0, 1.7, 1.7])
        for s in range(0, len(miss), 2048):
            d = ((lab[s:s + 2048, None, :] - _PAL_LAB[None]) ** 2).sum(-1)
            _LUT[miss[s:s + 2048]] = d.argmin(1).astype(np.int16)
        idx = _LUT[flat]
    return PALETTE[idx].reshape(q.shape)


def finish(rgb, alpha):
    """Quantise an RGB float image and combine with a 0/255 alpha mask."""
    out = np.zeros(rgb.shape[:2] + (4,), np.uint8)
    a = alpha > 0
    out[a, :3] = quantize(rgb[a])
    out[a, 3] = 255
    return out


# --------------------------------------------------------------------------
# voxel model
# --------------------------------------------------------------------------
class Model:
    """Dense voxel grid. Coordinates passed to the builders are *world voxel*
    coordinates (1/16 m); index (0,0,0) of the arrays is world voxel `org`.
    Each voxel is stored as R x R x R cells (X/Y/Z hold the cell centres in
    world voxel units)."""

    def __init__(self, x0, y0, z0, x1, y1, z1, seed=0):
        self.org = np.array([x0, y0, z0], np.int64)
        self.shape = ((x1 - x0) * R, (y1 - y0) * R, (z1 - z0) * R)
        self.m = np.zeros(self.shape, np.uint8)        # material id, 0 = empty
        self.c = np.zeros(self.shape + (3,), np.float32)  # base colour 0..255
        self.e = np.zeros(self.shape, bool)             # emissive (unshaded)
        self.rng = np.random.default_rng(seed)
        self.seed = seed
        _cell_coords(self)

    # ---- generic ------------------------------------------------------
    def put(self, mask, col, n=0.05, mat=1, emit=False, paint=False, grain=None, hue=0.0):
        """Fill voxels where `mask`. `col` = RGB tuple or f(X,Y,Z)->(N,3).
        `n` multiplicative brightness noise, `grain` axis (0/1/2) along which
        the noise is streaked (wood grain), `hue` per-voxel colour jitter."""
        if paint:
            mask = mask & (self.m > 0)
        idx = np.nonzero(mask)
        cnt = len(idx[0])
        if cnt == 0:
            return
        X, Y, Z = self.X[idx], self.Y[idx], self.Z[idx]
        if callable(col):
            c = np.asarray(col(X, Y, Z), np.float64).reshape(cnt, 3)
        else:
            c = np.broadcast_to(np.asarray(col, np.float64), (cnt, 3)).copy()
        if n:
            if grain is None:
                r = self.rng.random(cnt)
            else:
                a = [X, Y, Z]
                o = [a[k] for k in range(3) if k != grain]
                streak = ihash(np.floor(o[0]), np.floor(o[1]), seed=self.seed + 17)
                along = vnoise2(a[grain] * 0.25, o[0] + o[1] * 3.1, 1.0, self.seed + 5)
                r = 0.55 * streak + 0.25 * along + 0.2 * self.rng.random(cnt)
            c = c * (1.0 + n * (2.0 * r - 1.0))[:, None]
        if hue:
            c = c * (1.0 + hue * (self.rng.random((cnt, 3)) * 2 - 1))
        self.m[idx] = mat
        self.c[idx] = c
        self.e[idx] = emit

    def setv(self, x, y, z, col, mat=1, emit=False):
        """Set single voxels at world voxel coords (arrays ok), no noise.
        Fills all R^3 cells of each voxel."""
        i0 = (np.asarray(x) - self.org[0]) * R
        j0 = (np.asarray(y) - self.org[1]) * R
        k0 = (np.asarray(z) - self.org[2]) * R
        for a in range(R):
            for b in range(R):
                for d in range(R):
                    self.m[i0 + a, j0 + b, k0 + d] = mat
                    self.c[i0 + a, j0 + b, k0 + d] = col
                    self.e[i0 + a, j0 + b, k0 + d] = emit

    def cut(self, mask):
        self.m[mask] = 0
        self.e[mask] = False

    def boxmask(self, x0, y0, z0, x1, y1, z1):
        return ((self.X > x0) & (self.X < x1) & (self.Y > y0) & (self.Y < y1)
                & (self.Z > z0) & (self.Z < z1))

    # ---- primitives -----------------------------------------------------
    def box(self, x0, y0, z0, x1, y1, z1, col, **kw):
        self.put(self.boxmask(x0, y0, z0, x1, y1, z1), col, **kw)

    def cutbox(self, x0, y0, z0, x1, y1, z1):
        self.cut(self.boxmask(x0, y0, z0, x1, y1, z1))

    def rbox(self, x0, y0, z0, x1, y1, z1, col, r=1.0, top=True, **kw):
        """Box with rounded vertical edges (and top edges if `top`)."""
        X, Y, Z = self.X, self.Y, self.Z
        m = self.boxmask(x0, y0, z0, x1, y1, z1)
        dx = np.maximum(np.maximum(x0 + r - X, X - (x1 - r)), 0)
        dy = np.maximum(np.maximum(y0 + r - Y, Y - (y1 - r)), 0)
        dz = np.maximum(Z - (z1 - r), 0) if top else 0
        m &= (dx ** 2 + dy ** 2 + dz ** 2) <= r * r + 0.3
        self.put(m, col, **kw)

    def ell(self, cx, cy, cz, rx, ry, rz, col, **kw):
        m = ((self.X - cx) / rx) ** 2 + ((self.Y - cy) / ry) ** 2 + ((self.Z - cz) / rz) ** 2 <= 1.0
        self.put(m, col, **kw)

    def cyl(self, cx, cy, r, z0, z1, col, **kw):
        m = ((self.X - cx) ** 2 + (self.Y - cy) ** 2 <= r * r) & (self.Z > z0) & (self.Z < z1)
        self.put(m, col, **kw)

    def cylx(self, cy, cz, r, x0, x1, col, **kw):
        m = ((self.Y - cy) ** 2 + (self.Z - cz) ** 2 <= r * r) & (self.X > x0) & (self.X < x1)
        self.put(m, col, **kw)

    def cyly(self, cx, cz, r, y0, y1, col, **kw):
        m = ((self.X - cx) ** 2 + (self.Z - cz) ** 2 <= r * r) & (self.Y > y0) & (self.Y < y1)
        self.put(m, col, **kw)

    def seg(self, p0, p1, r, col, r1=None, **kw):
        """Capsule (tapered if r1) from p0 to p1 (world voxel coords)."""
        p0 = np.asarray(p0, float)
        p1 = np.asarray(p1, float)
        lo = np.minimum(p0, p1) - max(r, r1 or r) - 1
        hi = np.maximum(p0, p1) + max(r, r1 or r) + 1
        sub = ((self.X > lo[0]) & (self.X < hi[0]) & (self.Y > lo[1]) & (self.Y < hi[1])
               & (self.Z > lo[2]) & (self.Z < hi[2]))
        d = p1 - p0
        L2 = max(float(d @ d), 1e-9)
        X, Y, Z = self.X[sub], self.Y[sub], self.Z[sub]
        t = np.clip(((X - p0[0]) * d[0] + (Y - p0[1]) * d[1] + (Z - p0[2]) * d[2]) / L2, 0, 1)
        q = (X - p0[0] - t * d[0]) ** 2 + (Y - p0[1] - t * d[1]) ** 2 + (Z - p0[2] - t * d[2]) ** 2
        rr = r if r1 is None else r + (r1 - r) * t
        m = np.zeros(self.shape, bool)
        m[sub] = q <= rr * rr
        self.put(m, col, **kw)

    # ---- weathering ---------------------------------------------------------
    def grime(self, amount=0.22, height=10.0, blotch=0.18, freq=0.18, seed=1, tint=(0.95, 0.93, 0.9)):
        """Darken towards the base and in noisy blotches (dust/dirt)."""
        occ = self.m > 0
        X, Y, Z = self.X[occ], self.Y[occ], self.Z[occ]
        base = Z - self.org[2]
        g = amount * np.clip(1.0 - base / height, 0, 1) ** 1.5
        nz = fbm3(X, Y, Z, freq, 3, self.seed * 7 + seed)
        g = g + blotch * smooth(nz, 0.5, 0.8)
        c = self.c[occ]
        c = c * (1 - g)[:, None] * (1 - (1 - np.array(tint)) * np.clip(g * 3, 0, 1)[:, None])
        self.c[occ] = c

    def stain(self, col, amount=0.5, freq=0.2, lo=0.62, hi=0.8, mats=None, seed=3, zmax=None):
        """Blend towards `col` in noisy patches (rust, moss, soot...)."""
        occ = self.m > 0
        if mats is not None:
            occ &= np.isin(self.m, mats)
        if zmax is not None:
            occ &= self.Z < zmax
        X, Y, Z = self.X[occ], self.Y[occ], self.Z[occ]
        w = amount * smooth(fbm3(X, Y, Z, freq, 3, self.seed * 13 + seed), lo, hi)
        self.c[occ] = self.c[occ] * (1 - w[:, None]) + np.asarray(col, float) * w[:, None]

    # ---- transforms -----------------------------------------------------------
    def copy_from(self, arrays):
        self.m, self.c, self.e = arrays
        return self


def _cell_coords(mdl):
    ii = np.indices(mdl.shape)
    mdl.X = (ii[0] + 0.5) / R + mdl.org[0]
    mdl.Y = (ii[1] + 0.5) / R + mdl.org[1]
    mdl.Z = (ii[2] + 0.5) / R + mdl.org[2]


def transformed(src, m, c, e, org, seed=0):
    out = Model.__new__(Model)
    out.org = np.asarray(org, np.int64)
    out.shape = m.shape
    out.m, out.c, out.e = np.ascontiguousarray(m), np.ascontiguousarray(c), np.ascontiguousarray(e)
    out.rng = np.random.default_rng(seed)
    out.seed = seed
    _cell_coords(out)
    return out


def rot90(src, r, fx, fy):
    """Rotate a prop built in r0 (front +y, footprint fx x fy tiles with the
    north corner at world 0) to rotation r (front r1:+x, r2:-y, r3:-x).
    Result again has its footprint north corner at world (0,0)."""
    m, c, e = src.m, src.c, src.e
    # grid must be exactly the footprint in x/y for clean rotation
    if r == 0:
        return src
    if r == 1:   # (x, y) -> (y', x') with front +y -> +x
        f = lambda a: np.swapaxes(a, 0, 1)[:, ::-1]
    elif r == 2:
        f = lambda a: a[::-1, ::-1]
    else:
        f = lambda a: np.swapaxes(a, 0, 1)[::-1, :]
    m2, c2, e2 = f(m), f(c), f(e)
    return transformed(src, m2, c2, e2, (0, 0, src.org[2]), src.seed)


def rotate_any(src, theta):
    """Rotate about the world z axis through the origin by theta (radians),
    nearest-neighbour resampling (destination driven, no holes)."""
    nx, ny, nz = src.shape
    xs = np.array([src.org[0], src.org[0] + nx / R])
    ys = np.array([src.org[1], src.org[1] + ny / R])
    cx = np.array([xs[0], xs[1], xs[0], xs[1]], float)
    cy = np.array([ys[0], ys[0], ys[1], ys[1]], float)
    ct, st = np.cos(theta), np.sin(theta)
    rx = cx * ct - cy * st
    ry = cx * st + cy * ct
    x0, x1 = int(np.floor(rx.min())) - 1, int(np.ceil(rx.max())) + 1
    y0, y1 = int(np.floor(ry.min())) - 1, int(np.ceil(ry.max())) + 1
    gx, gy = np.meshgrid((np.arange(x0 * R, x1 * R) + 0.5) / R, (np.arange(y0 * R, y1 * R) + 0.5) / R,
                         indexing="ij")
    sx = gx * ct + gy * st
    sy = -gx * st + gy * ct
    ix = np.floor((sx - src.org[0]) * R).astype(int)
    iy = np.floor((sy - src.org[1]) * R).astype(int)
    ok = (ix >= 0) & (ix < nx) & (iy >= 0) & (iy < ny)
    ixc = np.clip(ix, 0, nx - 1)
    iyc = np.clip(iy, 0, ny - 1)
    m = src.m[ixc, iyc, :] * ok[..., None]
    c = src.c[ixc, iyc, :, :]
    e = src.e[ixc, iyc, :] & ok[..., None]
    return transformed(src, m.astype(np.uint8), c, e, (x0, y0, src.org[2]), src.seed)


def transpose_xy(src):
    """Mirror across the x=y plane (n-wall -> w-wall)."""
    m = np.swapaxes(src.m, 0, 1)
    c = np.swapaxes(src.c, 0, 1)
    e = np.swapaxes(src.e, 0, 1)
    return transformed(src, m, c, e, (src.org[1], src.org[0], src.org[2]), src.seed)


# --------------------------------------------------------------------------
# renderer
# --------------------------------------------------------------------------
# face code, normal, shade, pixel stencil relative to B = (2(i-j), i+j-2k)
FACES = (
    (0, (0, 0, 1), 1.00, ((-1, -2), (0, -2), (-1, -1), (0, -1))),  # top (+z)
    (1, (0, 1, 0), 0.80, ((-1, 0), (-1, 1), (-2, -1), (-2, 0))),   # +y (screen left side)
    (2, (1, 0, 0), 0.62, ((0, 0), (0, 1), (1, -1), (1, 0))),       # +x (screen right side)
)


def _box1d(a, axis, r):
    pad = [(0, 0)] * 3
    pad[axis] = (r + 1, r)
    c = np.cumsum(np.pad(a, pad), axis=axis)
    n = a.shape[axis]
    hi = np.take(c, np.arange(2 * r + 1, 2 * r + 1 + n), axis=axis)
    lo = np.take(c, np.arange(0, n), axis=axis)
    return (hi - lo) / (2 * r + 1)


def _smooth_shade(occ, r):
    d = occ.astype(np.float32)
    for ax in range(3):
        d = _box1d(d, ax, r)
    g = np.stack(np.gradient(d), -1)
    n = -g
    ln = np.linalg.norm(n, axis=-1, keepdims=True)
    n = np.where(ln > 1e-6, n / np.maximum(ln, 1e-6), np.array([0, 0, 1.0]))
    wpos = np.array([0.62, 0.80, 1.00])
    wneg = np.array([0.92, 0.86, 0.50])
    w = np.where(n > 0, wpos, wneg)
    return (n * n * w).sum(-1)


class Sprite:
    def __init__(self, rgba, anchor, depth=None, face=None):
        self.rgba = rgba
        self.anchor = anchor   # (ax, ay): pixel corner of world origin
        self.depth = depth
        self.face = face

    @property
    def w(self):
        return self.rgba.shape[1]

    @property
    def h(self):
        return self.rgba.shape[0]


def render(mdl, tex=None, outline="full", inner=0.62, ao=0.065, shadow=0.74,
           hilite=1.10, quant=False, out_col=0.32, sky_t=40, only=None, smooth_n=0):
    """Render a voxel Model to an HD Sprite (texels; anchor and size are
    multiples of HD). sky_t and smooth_n are in voxels (1/16 m).

    tex:     {material_id: f(P) -> (rgb (N,3), keep (N,) or None)} per-pixel
             texture; P has world voxel coords 'x','y','z' of the pixel centre
             on the face plane, 'f' face code, 'c' voxel colour, 'px','py'.
    outline: 'full' (1px around silhouette), 'top' (only above top faces), None
    inner:   darken factor for pixels just behind a nearer object's edge
    only:    material ids to keep after depth resolve (visibility masks)
    smooth_n: >0 shades with normals from blurred occupancy (radius) instead
             of per-face constants - removes staircase striping on models
             rotated by arbitrary angles (vehicles)
    """
    occ = mdl.m > 0
    nx, ny, nz = occ.shape
    P = np.pad(occ, R)

    def nb(dx, dy, dz):
        return P[R + dx:R + dx + nx, R + dy:R + dy + ny, R + dz:R + dz + nz]

    # cumulative occupancy along z for overhead (sky) shadow tests
    Pc = np.pad(occ, ((0, 1), (0, 1), (0, 0))).astype(np.int32)
    C = np.concatenate([np.zeros((nx + 1, ny + 1, 1), np.int32), np.cumsum(Pc, axis=2)], axis=2)

    shadeV = _smooth_shade(occ, smooth_n * R) if smooth_n else None
    allpx, allpy, alld, allc, allf, allm, allx, ally, allz, alle = ([] for _ in range(10))
    for code, nrm, shade, sten in FACES:
        exposed = occ & ~nb(*nrm)
        I, J, K = np.nonzero(exposed)
        if len(I) == 0:
            continue
        # ambient occlusion: occupancy around the cell in front of the face,
        # one and R cells away (a soft two-step falloff about a voxel wide)
        fi, fj, fk = I + nrm[0], J + nrm[1], K + nrm[2]
        a_edge = np.zeros(len(I))
        a_corn = np.zeros(len(I))
        axes = [k for k in range(3) if nrm[k] == 0]
        reach = (1,) if R == 1 else (1, R)
        for step in reach:
            for d1 in (-step, 0, step):
                for d2 in (-step, 0, step):
                    if d1 == 0 and d2 == 0:
                        continue
                    o = [0, 0, 0]
                    o[axes[0]] = d1
                    o[axes[1]] = d2
                    v = P[fi + o[0] + R, fj + o[1] + R, fk + o[2] + R] / len(reach)
                    if d1 == 0 or d2 == 0:
                        a_edge += v
                    else:
                        a_corn += v
        aof = np.clip(1.0 - (ao * 0.15 if smooth_n else ao) * (a_edge + 0.5 * a_corn), 0.55, 1.0)
        # overhead shadow: anything above the front cell within sky_t voxels
        ci = np.clip(fi, 0, nx)
        cj = np.clip(fj, 0, ny)
        k0 = np.clip(fk + 1, 0, nz)
        k1 = np.clip(fk + 1 + sky_t * R, 0, nz)
        blocked = (C[ci, cj, k1] - C[ci, cj, k0]) > 0
        shf = np.where(blocked, shadow, 1.0)
        col = mdl.c[I, J, K].astype(np.float64)
        em = mdl.e[I, J, K]
        lit = (shadeV[I, J, K] if shadeV is not None else shade) * aof * shf
        if code == 0:
            # rim highlight on exposed top edges
            rim = (~nb(1, 0, 0)[I, J, K]) | (~nb(0, 1, 0)[I, J, K])
        Wi, Wj, Wk = I + mdl.org[0] * R, J + mdl.org[1] * R, K + mdl.org[2] * R
        Bx = 2 * (Wi - Wj)
        By = Wi + Wj - 2 * Wk
        for si, (ox, oy) in enumerate(sten):
            px = Bx + ox
            py = By + oy
            f = lit.copy()
            if code == 0 and si >= 2 and hilite:
                f = np.where(rim, f * hilite, f)
            c = np.where(em[:, None], col, col * f[:, None])
            sx = px + 0.5
            sy = py + 0.5
            if code == 0:
                Zp = (Wk + 1).astype(float)
                xw = (sx / 2 + sy + 2 * Zp) / 2
                yw = (sy + 2 * Zp - sx / 2) / 2
                zw = Zp
            elif code == 1:
                Yp = (Wj + 1).astype(float)
                yw = Yp
                xw = Yp + sx / 2
                zw = (sx / 2 + 2 * Yp - sy) / 2
            else:
                Xp = (Wi + 1).astype(float)
                xw = Xp
                yw = Xp - sx / 2
                zw = (2 * Xp - sx / 2 - sy) / 2
            allpx.append(px)
            allpy.append(py)
            alld.append(Wi + Wj + Wk)
            allc.append(c)
            allf.append(np.full(len(I), code, np.int8))
            allm.append(mdl.m[I, J, K])
            allx.append(xw / R)
            ally.append(yw / R)
            allz.append(zw / R)
            alle.append(lit if True else None)
    if not allpx:
        return Sprite(np.zeros((1, 1, 4), np.uint8), (0, 0))
    px = np.concatenate(allpx)
    py = np.concatenate(allpy)
    dep = np.concatenate(alld)
    col = np.concatenate(allc)
    fc = np.concatenate(allf)
    mt = np.concatenate(allm)
    lit = np.concatenate(alle)
    keep = np.ones(len(px), bool)
    if tex:
        xw = np.concatenate(allx)
        yw = np.concatenate(ally)
        zw = np.concatenate(allz)
        for mid, fn in tex.items():
            sel = np.nonzero(mt == mid)[0]
            if len(sel) == 0:
                continue
            Pd = {"x": xw[sel], "y": yw[sel], "z": zw[sel], "f": fc[sel],
                  "c": col[sel] / np.maximum(lit[sel], 1e-6)[:, None], "lit": lit[sel],
                  "px": px[sel], "py": py[sel]}
            rgb, kp = fn(Pd)
            col[sel] = rgb * lit[sel][:, None]
            if kp is not None:
                keep[sel] = kp
    px, py, dep, col, fc, mt = px[keep], py[keep], dep[keep], col[keep], fc[keep], mt[keep]
    if len(px) == 0:
        return Sprite(np.zeros((1, 1, 4), np.uint8), (0, 0))
    # box aligned to the logical pixel grid: anchor and size multiples of HD
    minx = (px.min() - 2) // HD * HD
    miny = (py.min() - 2) // HD * HD
    W = int(-(-(px.max() + 3 - minx) // HD) * HD)
    H = int(-(-(py.max() + 3 - miny) // HD) * HD)
    key = (py - miny) * W + (px - minx)
    order = np.lexsort((dep, key))
    ks = key[order]
    last = np.r_[ks[1:] != ks[:-1], True]
    sel = order[last]
    img = np.zeros((H, W, 3))
    alpha = np.zeros((H, W), bool)
    depth = np.full((H, W), -10 ** 9, np.int64)
    face = np.full((H, W), -1, np.int8)
    yy = (py[sel] - miny).astype(int)
    xx = (px[sel] - minx).astype(int)
    img[yy, xx] = col[sel]
    alpha[yy, xx] = True
    depth[yy, xx] = dep[sel]
    face[yy, xx] = fc[sel]
    if only is not None:
        mb = np.zeros((H, W), np.int32)
        mb[yy, xx] = mt[sel]
        drop = alpha & ~np.isin(mb, only)
        alpha[drop] = False
        depth[drop] = -10 ** 9
        face[drop] = -1

    if inner:
        # darken the far pixel next to a much nearer pixel (internal edges)
        dk = np.zeros((H, W), bool)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nbd = np.roll(np.roll(depth, dy, 0), dx, 1)
            nba = np.roll(np.roll(alpha, dy, 0), dx, 1)
            dk |= alpha & nba & (nbd - depth > 5 * R)
        img[dk] *= inner
    if outline:
        add = np.zeros((H, W), bool)
        acc = np.zeros((H, W, 3))
        cnt = np.zeros((H, W))
        dirs = ((1, 0), (-1, 0), (0, 1), (0, -1)) if outline == "full" else ((-1, 0),)
        for dy, dx in dirs:
            na = np.roll(np.roll(alpha, dy, 0), dx, 1)
            if outline == "top":
                nf = np.roll(np.roll(face, dy, 0), dx, 1)
                na = na & (nf == 0)
            nc = np.roll(np.roll(img, dy, 0), dx, 1)
            m = (~alpha) & na
            add |= m
            acc[m] += nc[m]
            cnt[m] += 1
        img[add] = acc[add] / cnt[add][:, None] * out_col
        alpha = alpha | add
        face[add] = 3
    rgba = finish(img, alpha) if quant else np.dstack([np.clip(img, 0, 255).astype(np.uint8), alpha * 255]).astype(np.uint8)
    return Sprite(rgba, (int(-minx), int(-miny)), depth, face)


def place(spr, W, H, ax, ay):
    """Paste an HD sprite into a W x H (logical px) frame so its anchor lands
    on logical (ax, ay). Returns the HD frame and the clipped texel count."""
    W, H, ax, ay = W * HD, H * HD, ax * HD, ay * HD
    out = np.zeros((H, W, 4), np.uint8)
    ox = ax - spr.anchor[0]
    oy = ay - spr.anchor[1]
    sh, sw = spr.rgba.shape[:2]
    x0, y0 = max(0, ox), max(0, oy)
    x1, y1 = min(W, ox + sw), min(H, oy + sh)
    if x1 > x0 and y1 > y0:
        src = spr.rgba[y0 - oy:y1 - oy, x0 - ox:x1 - ox]
        m = src[..., 3] > 0
        out[y0:y1, x0:x1][m] = src[m]
    clipped = spr.rgba[..., 3].sum() // 255 - (out[..., 3] > 0).sum()
    return out, int(clipped)


def trim(spr):
    """Crop transparent borders (keeps the anchor consistent and the box on
    the logical pixel grid: offsets and sizes stay multiples of HD)."""
    a = spr.rgba[..., 3] > 0
    if not a.any():
        return Sprite(np.zeros((HD, HD, 4), np.uint8), (0, 0))
    ys, xs = np.nonzero(a)
    ax, ay = spr.anchor
    y0 = ay - -(-(ay - ys.min()) // HD) * HD
    x0 = ax - -(-(ax - xs.min()) // HD) * HD
    y1 = y0 + -(-(ys.max() + 1 - y0) // HD) * HD
    x1 = x0 + -(-(xs.max() + 1 - x0) // HD) * HD
    h, w = spr.rgba.shape[:2]
    pad = np.zeros((max(y1, h) - min(y0, 0), max(x1, w) - min(x0, 0), 4), np.uint8)
    oy, ox = -min(y0, 0), -min(x0, 0)
    pad[oy:oy + h, ox:ox + w] = spr.rgba
    return Sprite(pad[y0 + oy:y1 + oy, x0 + ox:x1 + ox].copy(), (ax - x0, ay - y0))


# --------------------------------------------------------------------------
# atlas packing
# --------------------------------------------------------------------------
def pack(items, page=2048, pad=1):
    """Shelf-pack [(key, rgba)] -> ({key: (page, x, y)}, [page arrays]).
    With HD art pass pad and page in texels, multiples of HD: positions then
    stay on the logical grid (x, y multiples of HD)."""
    order = sorted(range(len(items)), key=lambda i: (-items[i][1].shape[0], -items[i][1].shape[1], items[i][0]))
    pages = []
    place_ = {}
    cur = None
    for i in order:
        key, img = items[i]
        h, w = img.shape[:2]
        if w + pad > page or h + pad > page:
            raise ValueError("sprite too large: %s" % (key,))
        if cur is None or (cur["x"] + w + pad > page and cur["y"] + cur["rowh"] + h + pad > page) \
                or (cur["x"] + w + pad <= page and cur["y"] + h + pad > page):
            cur = {"x": pad, "y": pad, "rowh": 0, "img": np.zeros((page, page, 4), np.uint8)}
            pages.append(cur)
        if cur["x"] + w + pad > page:
            cur["x"] = pad
            cur["y"] += cur["rowh"] + pad
            cur["rowh"] = 0
            if cur["y"] + h + pad > page:
                cur = {"x": pad, "y": pad, "rowh": 0, "img": np.zeros((page, page, 4), np.uint8)}
                pages.append(cur)
        x, y = cur["x"], cur["y"]
        cur["img"][y:y + h, x:x + w] = img
        place_[key] = (len(pages) - 1, x, y)
        cur["x"] += w + pad
        cur["rowh"] = max(cur["rowh"], h)
    out = []
    for p in pages:
        a = p["img"][..., 3] > 0
        ys, xs = np.nonzero(a)
        hh = int(ys.max()) + 1 + pad if len(ys) else 1
        ww = int(xs.max()) + 1 + pad if len(xs) else 1
        hh = min(page, -(-hh // 4) * 4)    # HD sizes: whole logical pixels,
        ww = min(page, -(-ww // 4) * 4)    # and even mip levels
        out.append(p["img"][:hh, :ww])
    return place_, out
