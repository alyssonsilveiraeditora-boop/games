#!/usr/bin/env python3
"""gen_icons.py -- DEAD CITY icon generator (item icons, HUD/status glyphs, app icon).

Outputs (binding contract: docs/game/asset-contract.md section 4):
  assets/sprites/items/items.png + items.json   32x32 item icons, 16 columns
  assets/sprites/ui/status.png  + status.json   24x24 HUD/status glyphs, 16 columns
  assets/sprites/ui/icon.png (256x256) + icon.ico (16/32/48/64/128/256)
  production/qa/evidence/icons_preview.png       QA preview (items 2x, labelled)

Every pixel is drawn procedurally by this script (no external art or fonts in
the shipped assets). Output is deterministic: same data in -> same pixels out.

Item icons are driven by each item's `icon` hint in assets/data/items.json (+
items_extra.json): one draw function per `icon.shape`, parameterised by
`icon.colors`, with item-specific variants (by id / data block) and small
id-hash variation so items sharing a shape stay distinguishable.

Art rules (asset-contract.md): dark muted palette, no anti-aliasing, 1px dark
outline, light from the upper-left, 3-5 tones per colour.

Usage:
  python3 tools/asset-pipeline/gen_icons.py            # everything
  python3 tools/asset-pipeline/gen_icons.py --pages DIR # also write 4x review pages
"""
import argparse
import functools
import json
import math
import random
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
# items.json plus every items_*.json (items_extra.json, items_br.json...), the
# same family Data.family_files("items") loads in the game.
DATA_ITEMS = [ROOT / "assets/data/items.json"] + sorted((ROOT / "assets/data").glob("items_*.json"))
OUT_ITEMS_PNG = ROOT / "assets/sprites/items/items.png"
OUT_ITEMS_JSON = ROOT / "assets/sprites/items/items.json"
OUT_STATUS_PNG = ROOT / "assets/sprites/ui/status.png"
OUT_STATUS_JSON = ROOT / "assets/sprites/ui/status.json"
OUT_APP_PNG = ROOT / "assets/sprites/ui/icon.png"
OUT_APP_ICO = ROOT / "assets/sprites/ui/icon.ico"
OUT_PREVIEW = ROOT / "production/qa/evidence/icons_preview.png"

COLUMNS = 16
OUTLINE = (20, 17, 15)  # same family as the character/weapon sprite outline

# ----------------------------------------------------------------------------
# Colour: OKLab ramps (5 tones: 0 highlight, 1 light, 2 base, 3 shade, 4 deep)
# ----------------------------------------------------------------------------


def hex_rgb(h):
    if isinstance(h, (tuple, list)):
        return tuple(int(v) for v in h[:3])
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def rgb_hex(c):
    return "#%02x%02x%02x" % tuple(c[:3])


def _lin(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _gam(c):
    c = 12.92 * c if c <= 0.0031308 else 1.055 * (max(c, 0.0) ** (1 / 2.4)) - 0.055
    return int(max(0, min(255, round(c * 255))))


def oklab(rgb):
    r, g, b = (_lin(v) for v in rgb)
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l, m, s = (math.copysign(abs(v) ** (1 / 3), v) for v in (l, m, s))
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def from_oklab(L, a, b):
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l, m, s = l_ ** 3, m_ ** 3, s_ ** 3
    return (_gam(+4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            _gam(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            _gam(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))


# L offsets per tone, hue drift: highlights warm (+b), shadows cool/violet (-b,+a)
_RAMP = ((0.150, 0.000, 0.010), (0.072, 0.000, 0.005), (0.0, 0.0, 0.0),
         (-0.072, 0.003, -0.008), (-0.135, 0.005, -0.013))
_CHROMA_CAP = 0.10  # keeps everything muted


@functools.lru_cache(maxsize=None)
def ramp(col):
    """5-tone ramp for a colour: (highlight, light, base, shade, deep)."""
    rgb = hex_rgb(col)
    if rgb == OUTLINE:
        return (OUTLINE,) * 5
    L, a, b = oklab(rgb)
    out = []
    for dl, da, db in _RAMP:
        if dl > 0:
            k = 1.0 if L < 0.78 else max(0.35, (0.975 - L) / 0.195)
            LL = min(0.965, L + dl * k)
        elif dl < 0:
            LL = L + dl * (1.0 if L > 0.42 else 0.75)
            LL = max(LL, 0.285 if dl > -0.1 else 0.245)  # stay clear of the outline
            LL = min(LL, L - (0.02 if dl > -0.1 else 0.04))
        else:
            LL = L
        aa, bb = a + da, b + db
        C = math.hypot(aa, bb)
        if C > _CHROMA_CAP:
            aa, bb = aa * _CHROMA_CAP / C, bb * _CHROMA_CAP / C
        out.append(rgb if dl == 0 else from_oklab(LL, aa, bb))
    return tuple(out)


def mix(c1, c2, t):
    a, b = hex_rgb(c1), hex_rgb(c2)
    return rgb_hex(tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3)))


def tone_hex(col, t):
    return rgb_hex(ramp(col)[t])


# shared neutral materials (muted)
STEEL = "#8d9296"
STEEL_L = "#a7abad"
IRON = "#5c6064"
GUNMETAL = "#3c3e40"
DARK = "#3a3a36"
WOOD = "#8a6a44"
WOOD_L = "#a88a5a"
WOOD_D = "#6b4a32"
PAPER = "#d6cfbd"
CREAM = "#c9c2b0"
BONE = "#d8d4c8"
BRASS = "#b09a62"
COPPER = "#9a5f3a"
RUST = "#7a4a32"
BLOOD = "#6e2620"
GLASS = "#9aaab0"
ROPE = "#9a8a62"
CLOTH = "#8a8270"
LEAF = "#5d6b4a"
LEAF_L = "#7a8a5a"
FLESH = "#a8685a"
SOIL = "#4a3a2e"
FLAME = "#c28a3e"
BLACK = "#2a2a28"
OUT = rgb_hex(OUTLINE)

# ----------------------------------------------------------------------------
# Lighting
# ----------------------------------------------------------------------------
_L = np.array([-1.0, -1.0, 1.3])
_L /= np.linalg.norm(_L)
LX, LY, LZ = _L
LXY = math.hypot(LX, LY)
TONE_TH = (0.62, 0.22, -0.22, -0.58)

# material: (contrast, dither, noise)
MATS = {
    "matte": (1.0, 0.0, 0.0),
    "metal": (1.45, 0.0, 0.0),
    "plastic": (1.15, 0.0, 0.0),
    "glass": (1.35, 0.0, 0.0),
    "cloth": (0.85, 0.12, 0.10),
    "knit": (0.85, 0.0, 0.16),
    "wood": (1.0, 0.0, 0.05),
    "paper": (0.7, 0.0, 0.0),
    "organic": (1.0, 0.06, 0.10),
    "stone": (1.0, 0.10, 0.22),
    "rubber": (0.8, 0.0, 0.04),
    "leather": (1.1, 0.0, 0.06),
}
BAYER2 = np.array([[0.0, 0.5], [0.75, 0.25]]) - 0.375


def light(nx, ny, nz):
    d = nx * LX + ny * LY + nz * LZ
    return np.where(d >= LZ, (d - LZ) / (1 - LZ), (d - LZ) / (LZ + LXY))


def tone_of(s):
    t = np.full(s.shape, 4, np.int16)
    t[s > TONE_TH[3]] = 3
    t[s > TONE_TH[2]] = 2
    t[s > TONE_TH[1]] = 1
    t[s > TONE_TH[0]] = 0
    return t


def nb(m, dx, dy):
    """nb(m,dx,dy)[y,x] = m[y+dy, x+dx] (False outside)."""
    out = np.zeros_like(m)
    H, W = m.shape
    ys0, ys1 = max(0, -dy), min(H, H - dy)
    xs0, xs1 = max(0, -dx), min(W, W - dx)
    out[ys0:ys1, xs0:xs1] = m[ys0 + dy:ys1 + dy, xs0 + dx:xs1 + dx]
    return out


def dil4(m):
    return m | nb(m, 1, 0) | nb(m, -1, 0) | nb(m, 0, 1) | nb(m, 0, -1)


class Fr:
    """2D frame: local (u, v) -> screen (x, y). ang in degrees, screen y-down.
    Fr(ox, oy, -45): +u points to the upper right, +v to the lower right."""

    def __init__(self, ox=0.0, oy=0.0, ang=0.0):
        a = math.radians(ang)
        self.c, self.s, self.ox, self.oy = math.cos(a), math.sin(a), ox, oy

    def loc(self, X, Y):
        dx, dy = X - self.ox, Y - self.oy
        return dx * self.c + dy * self.s, -dx * self.s + dy * self.c

    def vec(self, nu, nv):
        return nu * self.c - nv * self.s, nu * self.s + nv * self.c

    def pt(self, u, v=0.0):
        return (self.ox + u * self.c - v * self.s, self.oy + u * self.s + v * self.c)


def D45(ox=16.0, oy=16.0):
    return Fr(ox, oy, -45)


# ----------------------------------------------------------------------------
# Icon canvas
# ----------------------------------------------------------------------------
PAD = 10


class Icon:
    """Layered pixel canvas. Pixels store (ramp id, tone, part id); the final
    image gets centred in its cell and wrapped in a 1px dark outline."""

    def __init__(self, S=32, seed=0, k=1.0):
        self.S = S
        self.k = k  # design-units -> pixels scale (auto-fit for oversize drawings)
        W = S + 2 * PAD
        self.W = W
        ys, xs = np.mgrid[0:W, 0:W].astype(float)
        self.PX = (xs - PAD).astype(np.int64)
        self.PY = (ys - PAD).astype(np.int64)
        self.X = (xs - PAD + 0.5 - S / 2) / k + S / 2
        self.Y = (ys - PAD + 0.5 - S / 2) / k + S / 2
        self.rid = np.full((W, W), -1, np.int16)
        self.tone = np.zeros((W, W), np.int16)
        self.pid = np.zeros((W, W), np.int16)
        self.ramps = []
        self._ri = {}
        self.npid = 0
        self.seed = seed
        self.center = True
        self.warn = []

    # ---- helpers --------------------------------------------------------
    def _r(self, col):
        key = rgb_hex(hex_rgb(col))
        if key not in self._ri:
            self._ri[key] = len(self.ramps)
            self.ramps.append(ramp(key))
        return self._ri[key]

    def _uv(self, fr):
        return (self.X, self.Y) if fr is None else fr.loc(self.X, self.Y)

    def hashn(self, salt=0):
        """deterministic per-pixel noise in [0,1)."""
        xs = self.PX + 977
        ys = self.PY + 613
        h = (xs * 374761393 + ys * 668265263 + (self.seed + salt * 7919) * 2246822519) & 0xFFFFFFFF
        h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
        return ((h ^ (h >> 16)) & 0xFFFF) / 65536.0

    @property
    def filled(self):
        return self.rid >= 0

    # ---- masks ------------------------------------------------------------
    def m_rect(self, x0, y0, x1, y1, r=0.0, fr=None):
        U, V = self._uv(fr)
        m = (U >= x0) & (U < x1) & (V >= y0) & (V < y1)
        if r > 0:
            cu, cv = (x0 + x1) / 2, (y0 + y1) / 2
            hu, hv = (x1 - x0) / 2, (y1 - y0) / 2
            qx = np.maximum(np.abs(U - cu) - (hu - r), 0)
            qy = np.maximum(np.abs(V - cv) - (hv - r), 0)
            m &= (qx * qx + qy * qy) <= r * r
        return m

    def m_ell(self, cx, cy, rx, ry, fr=None, k=1.0):
        U, V = self._uv(fr)
        return ((U - cx) / rx) ** 2 + ((V - cy) / ry) ** 2 <= k

    def m_poly(self, pts, fr=None):
        U, V = self._uv(fr)
        inside = np.zeros(U.shape, bool)
        n = len(pts)
        for i in range(n):
            x1, y1 = pts[i]
            x2, y2 = pts[(i + 1) % n]
            if y1 == y2:
                continue
            cond = (y1 > V) != (y2 > V)
            xint = (x2 - x1) * (V - y1) / (y2 - y1) + x1
            inside ^= cond & (U < xint)
        return inside

    def to_px(self, x, y):
        """design pixel (integer coords) -> canvas pixel index (with auto-fit scale)."""
        h = self.S / 2
        return (int(math.floor((math.floor(x) + 0.5 - h) * self.k + h)),
                int(math.floor((math.floor(y) + 0.5 - h) * self.k + h)))

    def m_px(self, pts, raw=False):
        m = np.zeros((self.W, self.W), bool)
        for x, y in pts:
            xi, yi = (int(x), int(y)) if raw else self.to_px(x, y)
            xi, yi = xi + PAD, yi + PAD
            if 0 <= xi < self.W and 0 <= yi < self.W:
                m[yi, xi] = True
        return m

    def m_line(self, x0, y0, x1, y1):
        """1px Bresenham line between integer pixel coords (inclusive)."""
        pts = []
        x0, y0 = self.to_px(round(x0), round(y0))
        x1, y1 = self.to_px(round(x1), round(y1))
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
        err = dx + dy
        while True:
            pts.append((x0, y0))
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy
        return self.m_px(pts, raw=True)

    # ---- normals ------------------------------------------------------------
    def n_cylx(self, xc, hw):
        """vertical cylinder (shading varies across x)."""
        return (self.X - xc) / hw, np.zeros_like(self.X)

    def n_cyly(self, yc, hh):
        return np.zeros_like(self.Y), (self.Y - yc) / hh

    def n_cyl(self, fr, vc, hv):
        """cylinder whose axis runs along the frame's u axis."""
        U, V = fr.loc(self.X, self.Y)
        k = (V - vc) / hv
        return fr.vec(np.zeros_like(k), k)

    def n_sph(self, cx, cy, rx, ry, fr=None, p=1.0):
        U, V = self._uv(fr)
        ku, kv = (U - cx) / rx, (V - cy) / ry
        if p != 1.0:
            r = np.sqrt(ku * ku + kv * kv) + 1e-9
            f = np.minimum(r, 1.0) ** p / r
            ku, kv = ku * f, kv * f
        if fr is None:
            return ku, kv
        return fr.vec(ku, kv)

    # ---- fill -----------------------------------------------------------------
    def fill(self, m, col, mat="matte", n=None, bevel=None, seam="shadow", tone=None,
             dt=0, cont=None, grain=None, noise=None, keep=False):
        """Paint mask m with colour col (5-tone ramp) using the given surface
        normal n=(nx, ny) (None = flat). seam: 'shadow' darkens existing pixels
        just below/right of the new part, 'full' also outlines it, 'none' off.
        keep=True only paints over already-filled pixels (decals/labels)."""
        m = m.copy()
        if keep:
            m &= self.filled
        if not m.any():
            return m
        r = self._r(col)
        if tone is not None:
            T = np.full(m.shape, tone, np.int16) + dt
        else:
            if n is None:
                nx = np.zeros(m.shape)
                ny = np.zeros(m.shape)
            else:
                nx, ny = (np.array(a, dtype=float) for a in n)
            if bevel is None:
                bevel = n is None
            if bevel:
                bw = 0.72 if bevel is True else float(bevel)
                top = m & ~nb(m, 0, -1)
                bot = m & ~nb(m, 0, 1)
                lef = m & ~nb(m, -1, 0)
                rig = m & ~nb(m, 1, 0)
                ny = ny - bw * top + bw * bot
                nx = nx - bw * lef + bw * rig
            mag = np.sqrt(nx * nx + ny * ny)
            sc = np.where(mag > 0.985, 0.985 / np.maximum(mag, 1e-6), 1.0)
            nx, ny = nx * sc, ny * sc
            nz = np.sqrt(np.maximum(0.0, 1 - nx * nx - ny * ny))
            s = light(nx, ny, nz)
            c, dith, noi = MATS[mat]
            if cont is not None:
                c = cont
            s = s * c
            if noise is not None:
                noi = noise
            if noi:
                s = s + noi * (self.hashn(r + 3) - 0.5) * 2
            if dith:
                yi = self.PY % 2
                xi = self.PX % 2
                s = s + dith * BAYER2[yi, xi] * 2
            if grain is not None:  # wood grain along frame u: (fr, strength)
                fr, gs = grain
                U, V = fr.loc(self.X, self.Y)
                row = np.floor(V * 1.0 + 0.5).astype(int)
                rh = ((row * 2654435761 + self.seed * 97) & 0xFFFF) / 65536.0
                streak = (rh > 0.62) * -1.0 + (rh < 0.12) * 0.6
                knot = self.hashn(r + 11) > 0.93
                s = s + gs * streak - gs * 1.3 * knot
            T = tone_of(s) + dt
        T = np.clip(T, 0, 4)
        if seam != "none":
            f = self.filled & ~m
            sh = (nb(m, 0, -1) | nb(m, -1, 0)) & f
            self.tone[sh] = np.maximum(np.minimum(self.tone[sh] + 1, 4), 3)
            if seam == "full":
                o = (nb(m, 0, 1) | nb(m, 1, 0)) & f & ~sh
                self.tone[o] = np.minimum(self.tone[o] + 1, 4)
        self.rid[m] = r
        self.tone[m] = T[m]
        self.npid += 1
        self.pid[m] = self.npid
        return m

    # ---- convenience primitives ----------------------------------------------
    def rect(self, x0, y0, x1, y1, col, r=0.0, fr=None, sh="flat", **kw):
        m = self.m_rect(x0, y0, x1, y1, r, fr)
        if sh == "cylx":
            kw.setdefault("n", self._ncyl_rect(fr, x0, x1, True))
        elif sh == "cyly":
            kw.setdefault("n", self._ncyl_rect(fr, y0, y1, False))
        elif sh == "sph":
            kw.setdefault("n", self.n_sph((x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2,
                                          (y1 - y0) / 2, fr, kw.pop("p", 1.0)))
        return self.fill(m, col, **kw)

    def _ncyl_rect(self, fr, a0, a1, across_x):
        c, h = (a0 + a1) / 2, (a1 - a0) / 2
        if fr is None:
            return self.n_cylx(c, h) if across_x else self.n_cyly(c, h)
        U, V = fr.loc(self.X, self.Y)
        if across_x:
            k = (U - c) / h
            return fr.vec(k, np.zeros_like(k))
        k = (V - c) / h
        return fr.vec(np.zeros_like(k), k)

    def ell(self, cx, cy, rx, ry, col, fr=None, sh="sph", p=1.0, k=1.0, **kw):
        m = self.m_ell(cx, cy, rx, ry, fr, k)
        if sh == "sph":
            kw.setdefault("n", self.n_sph(cx, cy, rx, ry, fr, p))
        elif sh == "cylx":
            kw.setdefault("n", self._ncyl_rect(fr, cx - rx, cx + rx, True))
        elif sh == "cyly":
            kw.setdefault("n", self._ncyl_rect(fr, cy - ry, cy + ry, False))
        return self.fill(m, col, **kw)

    def poly(self, pts, col, fr=None, sh="flat", p=1.0, **kw):
        m = self.m_poly(pts, fr)
        if sh != "flat":
            us = [q[0] for q in pts]
            vs = [q[1] for q in pts]
            u0, u1, v0, v1 = min(us), max(us), min(vs), max(vs)
            if sh == "sph":
                kw.setdefault("n", self.n_sph((u0 + u1) / 2, (v0 + v1) / 2, (u1 - u0) / 2,
                                              (v1 - v0) / 2, fr, p))
            elif sh == "cylx":
                kw.setdefault("n", self._ncyl_rect(fr, u0, u1, True))
            elif sh == "cyly":
                kw.setdefault("n", self._ncyl_rect(fr, v0, v1, False))
        return self.fill(m, col, **kw)

    def seg(self, x0, y0, x1, y1, r0, col, r1=None, cap=True, **kw):
        """tapered capsule from (x0,y0) radius r0 to (x1,y1) radius r1, shaded
        as a cylinder along its axis."""
        if r1 is None:
            r1 = r0
        X, Y = self.X, self.Y
        dx, dy = x1 - x0, y1 - y0
        L2 = dx * dx + dy * dy or 1e-9
        t_raw = ((X - x0) * dx + (Y - y0) * dy) / L2
        t = np.clip(t_raw, 0, 1)
        px, py = x0 + t * dx, y0 + t * dy
        ox, oy = X - px, Y - py
        rr = r0 + (r1 - r0) * t
        d = np.sqrt(ox * ox + oy * oy)
        m = d <= rr
        if not cap:
            m &= (t_raw >= 0) & (t_raw <= 1)
        kw.setdefault("n", (ox / np.maximum(rr, 1e-6), oy / np.maximum(rr, 1e-6)))
        return self.fill(m, col, **kw)

    def px(self, x, y, col, tone=2, **kw):
        kw.setdefault("seam", "none")
        return self.fill(self.m_px([(x, y)]), col, tone=tone, **kw)

    def pxs(self, pts, col, tone=2, **kw):
        kw.setdefault("seam", "none")
        return self.fill(self.m_px(pts), col, tone=tone, **kw)

    def line(self, x0, y0, x1, y1, col, tone=2, **kw):
        kw.setdefault("seam", "none")
        return self.fill(self.m_line(x0, y0, x1, y1), col, tone=tone, **kw)

    def poly_line(self, pts, col, tone=2, **kw):
        m = np.zeros((self.W, self.W), bool)
        for a, b in zip(pts, pts[1:]):
            m |= self.m_line(a[0], a[1], b[0], b[1])
        kw.setdefault("seam", "none")
        return self.fill(m, col, tone=tone, **kw)

    def tube(self, pts, radii, col, **kw):
        """smooth tube along a polyline with per-vertex radii (cylinder shading)."""
        X, Y = self.X, self.Y
        best = np.full(X.shape, 1e9)
        NX = np.zeros(X.shape)
        NY = np.zeros(X.shape)
        if not isinstance(radii, (list, tuple)):
            radii = [radii] * len(pts)
        for i in range(len(pts) - 1):
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            r0, r1 = radii[i], radii[i + 1]
            dx, dy = x1 - x0, y1 - y0
            L2 = dx * dx + dy * dy or 1e-9
            t = np.clip(((X - x0) * dx + (Y - y0) * dy) / L2, 0, 1)
            ox, oy = X - (x0 + t * dx), Y - (y0 + t * dy)
            r = np.maximum(r0 + (r1 - r0) * t, 1e-6)
            ratio = np.sqrt(ox * ox + oy * oy) / r
            better = ratio < best
            best = np.where(better, ratio, best)
            NX = np.where(better, ox / r, NX)
            NY = np.where(better, oy / r, NY)
        kw.setdefault("n", (NX, NY))
        return self.fill(best <= 1.0, col, **kw)

    def shade(self, m, dt):
        m = m & self.filled
        self.tone[m] = np.clip(self.tone[m] + dt, 0, 4)

    def cut(self, m):
        self.rid[m] = -1

    def stamp(self, x, y, rows, cols, keep=False):
        """ASCII stamp. '0'-'4' = tone of cols[0], 'a'-'e' tones of cols[1],
        'A'-'E' tones of cols[2], 'k' = outline colour, '_' = cut (hole),
        '.' / ' ' = skip."""
        groups = {}
        cut = []
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch in ". ":
                    continue
                p = (x + i, y + j)
                if ch == "_":
                    cut.append(p)
                elif ch == "k":
                    groups.setdefault((OUT, 2), []).append(p)
                elif ch in "01234":
                    groups.setdefault((cols[0], int(ch)), []).append(p)
                elif ch in "abcde":
                    groups.setdefault((cols[1], "abcde".index(ch)), []).append(p)
                elif ch in "ABCDE":
                    groups.setdefault((cols[2], "ABCDE".index(ch)), []).append(p)
        for (c, t), pts in groups.items():
            self.fill(self.m_px(pts), c, tone=t, seam="none", keep=keep)
        if cut:
            self.cut(self.m_px(cut))

    # ---- output ---------------------------------------------------------------------
    def bbox(self):
        ys, xs = np.nonzero(self.filled)
        if len(xs) == 0:
            return None
        return xs.min(), ys.min(), xs.max(), ys.max()

    def render(self, outline=True):
        S, W = self.S, self.W
        bb = self.bbox()
        img = np.zeros((S, S, 4), np.uint8)
        if bb is None:
            self.warn.append("empty")
            return img
        x0, y0, x1, y1 = bb
        w, h = x1 - x0 + 1 + 2, y1 - y0 + 1 + 2
        if w > S or h > S:
            self.warn.append("overflow %dx%d" % (w, h))
        if self.center:
            ox = x0 - 1 - (S - w) // 2
            oy = y0 - 1 - (S - h) // 2
        else:
            ox, oy = PAD, PAD
        rgb = np.zeros((W, W, 3), np.uint8)
        a = np.zeros((W, W), np.uint8)
        f = self.filled
        for ri, rp in enumerate(self.ramps):
            for t in range(5):
                mm = f & (self.rid == ri) & (self.tone == t)
                if mm.any():
                    rgb[mm] = rp[t]
                    a[mm] = 255
        if outline:
            o = dil4(f) & ~f
            rgb[o] = OUTLINE
            a[o] = 255
        ys = slice(max(oy, 0), max(oy, 0) + S)
        xs = slice(max(ox, 0), max(ox, 0) + S)
        sub_rgb = rgb[ys, xs]
        sub_a = a[ys, xs]
        img[:sub_rgb.shape[0], :sub_rgb.shape[1], :3] = sub_rgb
        img[:sub_a.shape[0], :sub_a.shape[1], 3] = sub_a
        self.size = (w, h)
        return img


# ----------------------------------------------------------------------------
# Item wrapper
# ----------------------------------------------------------------------------
class It:
    def __init__(self, d):
        self.d = d
        self.id = d["id"]
        self.cat = d.get("category", "misc")
        ic = d.get("icon") or {}
        self.shape = ic.get("shape", "")
        self.cols = [c for c in (ic.get("colors") or []) if isinstance(c, str)]
        self.h = zlib.crc32(self.id.encode("utf-8"))
        self.rng = random.Random(self.h)

    def c(self, i, default=None):
        if i < len(self.cols):
            return self.cols[i]
        if default is not None:
            return default
        base = self.cols[0] if self.cols else CLOTH
        return tone_hex(base, 3 if i == 1 else 1)

    def hb(self, n, salt=0):
        """id-hash bucket in [0, n)."""
        return ((self.h >> (salt * 5 % 27)) ^ (self.h * (salt + 1))) % n

    def data(self, block, key, default=None):
        return (self.d.get(block) or {}).get(key, default)


SHAPES = {}


def shape(*names):
    def deco(fn):
        for n in names:
            SHAPES[n] = fn
        return fn
    return deco


# ----------------------------------------------------------------------------
# Small shared pictograms (ASCII stamps; '#'-free so they read at 1x)
# ----------------------------------------------------------------------------
PICTO = {
    "beans": [".12.12", "122123", ".23.23", "..12..", ".1223.", "..33.."],
    "bowl": ["......", "122221", ".2223.", "..33..", "......"],
    "fish": ["..1...", ".1221.2", "1k2223.", ".2333.3", "..3...."],
    "corn": ["..12..", ".1a2a.", ".a2a2.", ".2a2a.", ".a2a3.", "..b3b.", ".b...b"],
    "peach": [".b.....", "..b12..", ".1122.", ".12223.", ".2223.", "..33.."],
    "drop": ["..1..", ".112.", ".122.", "12223", "12223", ".233."],
    "bone": ["1...12", "21112.", ".2223.", ".2223.", "23332.", "3...33"],
    "cube": [".1111.", "122222", "122223", "122223", ".2333."],
    "grain": ["1.1.1", ".2.2.", "1.2.1", ".2.2.", "..2.."],
    "wheat": ["..1..", ".121.", "..2..", ".121.", "..2..", ".121.", "..2..", "..3.."],
    "cross": ["..12..", "..22..", "122223", "222233", "..23..", "..33.."],
    "pot": ["......", "2122213", ".22223.", ".22223.", "..333.."],
    "sprout": ["11...", "122.1", ".2212", "..2..", ".333."],
    "bolt": ["...12", "..12.", ".1222", "..23.", ".23..", "23..."],
    "wrench": ["1...1", "12.12", ".222.", "..2..", "..2..", ".123.", ".2.3."],
    "hammer": ["11112", "12223", "..2..", "..2..", "..3..", "..3.."],
    "crosshair": ["..2..", ".222.", "22.22", ".222.", "..2.."],
    "tent": ["...1...", "..121..", ".12.22.", "1222.23"],
    "brick": ["1222.12", "2223.22", ".12221.", "2223.23"],
    "fire": ["..1..", ".12..", ".121.", "12221", ".233."],
    "hook": [".11.", "..2.", "..2.", "1.2.", ".22."],
    "lines": ["1111.", ".....", "2222.", ".....", "222.."],
    "heart": [".12.12", "122223", ".2223.", "..23.."],
    "star": ["..1..", "12221", ".223.", ".2.3."],
}


def picto(ic, name, x, y, col, keep=True):
    rows = PICTO[name]
    # map digits to colour, letters to a darker variant for two-tone pictos
    ic.stamp(x, y, rows, [col, tone_hex(col, 3), col], keep=keep)


# === SHAPES ==================================================================


def dseg(ic, F, u0, u1, r0, col, r1=None, v=0.0, **kw):
    """capsule along a frame's u axis (diagonal tools)."""
    x0, y0 = F.pt(u0, v)
    x1, y1 = F.pt(u1, v)
    return ic.seg(x0, y0, x1, y1, r0, col, r1=r1, **kw)


def ring_lower(ic, cx, cy, rx, ry, th=1.0):
    """lower arc (1px) of an ellipse: for rims and ridges on upright cylinders."""
    return ic.m_ell(cx, cy, rx, ry) & ~ic.m_ell(cx, cy - th, rx, ry)


def annulus(ic, cx, cy, r_out, r_in, fr=None, ry_out=None, ry_in=None):
    return ic.m_ell(cx, cy, r_out, ry_out or r_out, fr) & ~ic.m_ell(cx, cy, r_in, ry_in or r_in, fr)


# ------------------------------------------------------------------ cans/tins
def _can(ic, x0, x1, ytop, ybot, ry, body, label=None, lab=None, mat="metal",
         lid=None, ridges=True, open_top=False):
    cx, hw = (x0 + x1) / 2, (x1 - x0) / 2
    m = ic.m_rect(x0, ytop, x1, ybot) | ic.m_ell(cx, ybot, hw, ry)
    ic.fill(m, body, mat, n=ic.n_cylx(cx, hw))
    if ridges:
        for yy in (ytop + 2.2, ybot - 1.6):
            ic.shade(ring_lower(ic, cx, yy, hw, ry) & m, 1)
    if label is not None:
        ly0, ly1 = lab
        lm = (ic.m_rect(x0, ly0, x1, ly1) | ic.m_ell(cx, ly1, hw, ry)) & \
            ~(ic.m_rect(x0, ly0 - ry - 3, x1, ly0) | ic.m_ell(cx, ly0, hw, ry))
        ic.fill(lm & m, label, "paper", n=ic.n_cylx(cx, hw), cont=1.05, seam="none")
    lid = lid or body
    ic.fill(ic.m_ell(cx, ytop, hw, ry), lid, "metal", tone=1, seam="shadow")
    inner = ic.m_ell(cx, ytop + 0.3, hw - 1.4, max(ry - 0.9, 0.6))
    if open_top:
        ic.fill(inner, lid, tone=4, seam="none")
        ic.fill(inner & ~ic.m_ell(cx, ytop - 1.0, hw - 1.4, max(ry - 0.9, 0.6)) & nb(inner, 0, -1),
                body, tone=3, seam="none")
    else:
        ic.fill(inner, lid, tone=3, seam="none")
        ic.fill(inner & ic.m_ell(cx, ytop + 1.1, hw - 1.6, max(ry - 1.0, 0.6)), lid, tone=2, seam="none")
    return m


def _label_center(lab):
    return (lab[0] + lab[1]) / 2


@shape("can")
def sh_can(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i in ("soda", "beer"):
        m = ic.m_rect(10, 6, 22, 27) | ic.m_ell(16, 27, 6, 1.6)
        ic.fill(m, c0, "plastic", n=ic.n_cylx(16, 6))
        ic.fill((ic.m_rect(10, 25, 22, 27) | ic.m_ell(16, 27, 6, 1.6)) & m, STEEL, "metal",
                n=ic.n_cylx(16, 6), seam="none")
        ic.poly([(11, 3.6), (21, 3.6), (22, 6.4), (10, 6.4)], STEEL, mat="metal", sh="cylx", seam="none")
        ic.fill(ic.m_ell(16, 3.8, 5, 1.5), STEEL_L, tone=1, seam="shadow")
        ic.pxs([(15, 3), (16, 3), (17, 4)], DARK, tone=3)
        if i == "soda":
            band = (ic.Y >= 13 + 1.6 * np.sin((ic.X - 10) / 12 * 2 * np.pi)) & \
                   (ic.Y < 16.5 + 1.6 * np.sin((ic.X - 10) / 12 * 2 * np.pi))
            ic.fill(band & m, c1, "plastic", n=ic.n_cylx(16, 6), seam="none")
        else:
            ic.fill(ic.m_rect(10, 14, 22, 19) & m, c1, "metal", n=ic.n_cylx(16, 6), seam="none")
            ic.fill(ic.m_ell(16, 16.5, 2.6, 2.0) & m, c0, tone=3, seam="none")
            ic.px(16, 16, c0, tone=1)
        return
    if i == "canned_tuna":
        lab = (13, 18)
        _can(ic, 5, 27, 11, 20, 3.2, STEEL, c0, lab)
        picto(ic, "fish", 13, 13, c1)
        return
    if i == "canned_sardines":
        ic.rect(4, 11, 28, 24, STEEL, r=4, mat="metal", dt=1)
        ic.rect(4, 9, 28, 22, c0, r=4, mat="metal")
        ic.rect(7, 11, 25, 20, c0, r=3, sh="flat", dt=1, seam="none")
        ic.rect(8, 12, 24, 19, c1, r=2, mat="paper", seam="none")
        picto(ic, "fish", 13, 13, c0)
        ring = annulus(ic, 6.5, 15.5, 2.6, 1.3)
        ic.fill(ring, STEEL_L, "metal", n=ic.n_sph(6.5, 15.5, 2.6, 2.6), seam="shadow")
        return
    if i == "canned_meat":
        ic.poly([(8, 8), (24, 8), (27, 26), (5, 26)], STEEL, mat="metal", sh="cylx")
        ic.poly([(7, 12), (25, 12), (26, 21), (6, 21)], c0, mat="paper", sh="cylx", seam="none")
        ic.rect(9, 15, 23, 17, c1, sh="flat", seam="none", keep=True)
        ic.fill(ic.m_rect(8, 6, 24, 8), STEEL_L, "metal", tone=1)
        ic.seg(22, 6.5, 27, 4.5, 0.9, STEEL_L, mat="metal")
        ic.fill(annulus(ic, 27.5, 4.5, 1.8, 0.7), STEEL_L, "metal", tone=1)
        return
    if i == "empty_can":
        m = _can(ic, 7, 25, 7, 26, 2.6, c0, None, ridges=True, open_top=True)
        ic.poly([(18, 6.5), (24, 3), (26, 4), (21, 7.5)], c0, mat="metal", sh="flat", seam="shadow")
        ic.fill(ic.m_rect(7, 14, 13, 19) & m, c1, "paper", n=ic.n_cylx(16, 9), seam="none")
        noise = ic.hashn(5) > 0.93
        ic.fill(noise & m & ~ic.m_ell(16, 7, 9, 2.6), RUST, tone=3, seam="none", keep=True)
        return
    if i == "tin_can_alarm":
        ic.poly_line([(3, 7), (10, 9), (17, 9), (24, 8), (29, 6)], ROPE, tone=2)
        for (x0, yt, hgt) in ((5, 12, 9), (16, 14, 9)):
            ic.line(x0 + 4, 9, x0 + 4, yt - 1, ROPE, tone=3)
            _can(ic, x0, x0 + 9, yt, yt + hgt, 1.5, c0, None, ridges=False)
            ic.fill(ic.m_rect(x0, yt + 3, x0 + 9, yt + 6), c1, "paper",
                    n=ic.n_cylx(x0 + 4.5, 4.5), seam="none", keep=True)
        ic.poly_line([(26, 7), (27, 11)], ROPE, tone=3)
        _can(ic, 24, 30, 12, 18, 1.2, c0, None, ridges=False)
        return
    # standard food can (label + pictogram by content)
    tall = i == "milk_powder"
    x0, x1 = (8, 24) if tall else (6, 26)
    ytop, ybot = (5, 26) if tall else (7, 25)
    lab = (9, 22) if not tall else (8, 24)
    _can(ic, x0, x1, ytop, ybot, 2.6, STEEL, c0, lab, lid=(c1 if tall else None))
    cy = int(_label_center(lab))
    pic = {"canned_beans": "beans", "canned_soup": "bowl", "canned_corn": "corn",
           "canned_peaches": "peach", "condensed_milk": "drop", "milk_powder": "drop",
           "dog_food": "bone", "canned_meat": "bone"}.get(i)
    if i in ("canned_soup", "canned_peaches", "milk_powder"):
        ic.fill((ic.m_rect(x0, cy - 3, x1, cy + 4)) & ic.filled & (ic.rid == ic._r(c0)), c1, "paper",
                n=ic.n_cylx(16, (x1 - x0) / 2), seam="none")
        if pic:
            picto(ic, pic, 13, cy - 3, c0)
    elif pic:
        picto(ic, pic, 13, cy - 3, c1)
    else:
        ic.fill(ic.m_rect(x0, cy - 1, x1, cy + 1) & (ic.rid == ic._r(c0)), c1, seam="none", tone=2)
    # thin print lines near the label bottom
    ic.fill(ic.m_rect(11, lab[1] - 2, 21, lab[1] - 1) & (ic.rid == ic._r(c0)), c0, tone=4, seam="none")


# ------------------------------------------------------------------ bottles
def _bottle(ic, cx, ytop, ybot, hw, nw, sh_y, neck_y, glass, liquid=None, liq_y=None,
            mat="glass", cap=None, cap_h=2):
    body = ic.m_rect(cx - hw, sh_y, cx + hw, ybot, r=1.6)
    shoulder = ic.m_poly([(cx - nw, neck_y), (cx + nw, neck_y), (cx + hw, sh_y + 1.5), (cx - hw, sh_y + 1.5)])
    neck = ic.m_rect(cx - nw, ytop, cx + nw, neck_y + 0.5)
    whole = body | shoulder | neck
    ic.fill(whole, glass, mat, n=ic.n_cylx(cx, hw))
    ic.fill(neck, glass, mat, n=ic.n_cylx(cx, nw), seam="none")
    if liquid is not None:
        lm = whole & (ic.Y >= liq_y)
        ic.fill(lm, liquid, mat, n=ic.n_cylx(cx, hw), seam="none")
        ic.fill(lm & (ic.Y < liq_y + 1), liquid, tone=1, seam="none")
    # specular streak
    ic.fill(whole & (np.abs(ic.X - (cx - hw + 2)) < 0.6) & (ic.Y > sh_y + 1) & (ic.Y < ybot - 2),
            glass if liquid is None else liquid, tone=0, seam="none")
    if cap:
        ic.rect(cx - nw - 0.5, ytop - cap_h, cx + nw + 0.5, ytop + 0.5, cap, sh="cylx", mat="plastic")
    return whole


@shape("bottle")
def sh_bottle(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "plastic_jug":
        body = ic.rect(7, 9, 25, 29, c0, r=3, sh="sph", p=2.2, mat="plastic")
        handle = annulus(ic, 21, 8.5, 4.5, 2.2, ry_out=4.5, ry_in=2.4) & (ic.Y < 10)
        ic.fill(handle | ic.m_rect(19, 6, 25, 10) & ~ic.m_ell(21, 9.5, 2.0, 2.0), c0, "plastic",
                n=ic.n_sph(21, 8, 4.5, 4.5))
        ic.rect(9, 5, 15, 10, c0, sh="cylx", mat="plastic")
        ic.rect(8.5, 3, 15.5, 6, c1, sh="cylx", mat="plastic")
        ic.fill(ic.m_rect(8, 15, 24, 23), c1, "paper", n=ic.n_cylx(16, 9), keep=True, seam="none")
        ic.fill(ic.m_rect(10, 17, 22, 18) | ic.m_rect(10, 20, 18, 21), c1, tone=4, keep=True, seam="none")
        return
    if i == "alcohol_70":
        w = _bottle(ic, 16, 6, 29, 6, 2.5, 11, 8, c0, mat="plastic", cap=c1, cap_h=3)
        ic.fill(ic.m_rect(10, 15, 22, 24) & w, c1, "paper", n=ic.n_cylx(16, 6), seam="none")
        ic.stamp(14, 17, [".00.", "0000", "0000", ".00."], [c0])
        return
    if i == "gasoline_bottle":
        w = _bottle(ic, 16, 5, 29, 6, 2.5, 11, 8, "#b8b4a0", liquid=c0, liq_y=13, mat="plastic",
                    cap=c1)
        ic.fill(ic.m_rect(10, 17, 22, 22) & w, "#c9c2b0", "paper", n=ic.n_cylx(16, 6), seam="none")
        picto(ic, "drop", 14, 17, c1)
        return
    if i == "molotov":
        c2 = it.c(2, CLOTH)
        _bottle(ic, 15, 8, 30, 6, 2, 15, 11, c0, liquid=c1, liq_y=19)
        ic.poly([(12.5, 8), (17.5, 8), (18, 4), (22, 0.5), (25, 2), (23, 6), (19.5, 9), (18, 12), (12.5, 12)],
                c2, mat="cloth", sh="flat")
        ic.fill(ic.m_line(19, 5, 23, 2) & ic.filled, c2, tone=0, seam="none")
        ic.line(14, 10, 17, 10, c2, tone=4)
        ic.pxs([(18, 3), (19, 4)], SOIL, tone=3)
        return
    if i == "empty_glass_bottle":
        _bottle(ic, 16, 4, 29, 6, 2, 14, 9, c0)
        ic.fill(ic.m_rect(14, 2, 18, 4), c0, tone=1)
        ic.fill(ic.m_rect(11, 25, 21, 28), c0, tone=3, keep=True, seam="none")
        return
    # cachaca & generic: glass bottle with label
    w = _bottle(ic, 16, 5, 29, 6, 2, 14, 10, "#a8ad9a", liquid=c0, liq_y=13)
    ic.rect(13.5, 2.5, 18.5, 5.5, STEEL, sh="cylx", mat="metal")
    ic.fill(ic.m_rect(10, 17, 22, 25) & w, c1, "paper", n=ic.n_cylx(16, 6), seam="none")
    ic.fill(ic.m_rect(12, 19, 20, 20) | ic.m_rect(13, 22, 19, 23), c1, tone=0, seam="none")


@shape("bottle_small")
def sh_bottle_small(ic, it):
    c0, c1 = it.c(0), it.c(1)
    w = _bottle(ic, 16, 11, 29, 7, 2.5, 16, 13, c0)
    ic.rect(12.5, 6, 19.5, 12, DARK, r=1, sh="cylx", mat="plastic")
    ic.ell(16, 4.5, 2.4, 2.6, "#5a5048", mat="rubber")
    ic.fill(ic.m_rect(9, 19, 23, 26) & w, c1, "paper", n=ic.n_cylx(16, 7), seam="none")
    ic.stamp(14, 20, [".a.", "aaa", ".a."], [c1, BLOOD])
    ic.fill(ic.m_rect(11, 24, 21, 25), c1, tone=4, seam="none", keep=True)


@shape("oil_bottle")
def sh_oil_bottle(ic, it):
    c0, c1 = it.c(0), it.c(1)
    w = _bottle(ic, 16, 5, 29, 6, 2, 12, 8, "#b5ad8a", liquid=c0, liq_y=10, mat="plastic", cap=c1)
    ic.fill(ic.m_rect(10, 16, 22, 23) & w, c1, "paper", n=ic.n_cylx(16, 6), seam="none")
    picto(ic, "drop", 14, 17, c0)


@shape("water_bottle")
def sh_water_bottle(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "canteen":
        ic.ell(16, 18, 10, 10, c0, mat="cloth", p=1.6)
        ic.fill(ring_lower(ic, 16, 18, 10, 10, 1.0) | annulus(ic, 16, 18, 10, 9.0), c0, tone=3,
                seam="none", keep=True)
        ic.ell(16, 18, 7, 7, c0, sh="flat", dt=0, seam="full", mat="cloth")
        ic.rect(12.5, 5, 19.5, 9, c1, sh="cylx", mat="metal")
        ic.rect(13.5, 3, 18.5, 5.5, c1, sh="cylx", mat="metal")
        ic.poly_line([(19, 7), (23, 8), (26, 12)], c1, tone=3)
        ic.fill(annulus(ic, 25.5, 11.5, 1.6, 0.6), c1, tone=1)
        return
    glass = c0 if i != "empty_bottle" else c0
    liq = None
    liq_y = None
    if i == "water_bottle":
        glass, liq, liq_y = "#a8b4b8", c0, 11
    elif i == "water_bottle_tainted":
        glass, liq, liq_y = "#a8a890", c0, 13
    w = _bottle(ic, 16, 6, 29, 6, 2.5, 11, 8, glass, liquid=liq, liq_y=liq_y, mat="glass",
                cap=(c1 if i != "empty_bottle" else None))
    # ridges
    for yy in (13, 26):
        ic.shade(ic.m_rect(10, yy, 22, yy + 1) & w, 1)
    if len(it.cols) > 1 and i != "empty_bottle":
        ic.fill(ic.m_rect(10, 16, 22, 22) & w, c1, "paper", n=ic.n_cylx(16, 6), seam="none")
        picto(ic, "drop", 14, 16, liq or c0)
    if i == "water_bottle_tainted":
        sp = (ic.hashn(9) > 0.85) & w & (ic.Y > 22)
        ic.fill(sp, SOIL, tone=2, seam="none")
    if i == "empty_bottle":
        ic.fill(ic.m_rect(13, 4, 19, 6), "#8a9296", tone=2, seam="none")
        ic.line(11, 17, 15, 21, glass, tone=4)
        ic.line(17, 23, 21, 19, glass, tone=3)
        ic.line(12, 22, 13, 23, glass, tone=0)


# ------------------------------------------------------------------ books
BOOK_EMBLEM = {"carpentry": "hammer", "mechanics": "wrench", "medicine": "cross",
               "farming": "sprout", "cooking": "pot", "electrical": "bolt",
               "fishing": "fish", "survival": "fire", "construction": "brick",
               "aiming": "crosshair"}


@shape("book")
def sh_book(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    skill = it.data("book", "skill", "") or ""
    thin = it.id.startswith("novel") or skill == ""
    # page block (visible at right and bottom)
    ic.rect(10, 5, 26, 28, PAPER, sh="flat", mat="paper")
    pages = ic.m_rect(24, 5, 26, 28)
    ic.fill(pages & ((np.floor(ic.Y) % 2) == 0), PAPER, tone=3, seam="none", keep=True)
    # cover
    ic.rect(8, 3, 24, 27, c0, r=1, mat="leather" if i.startswith("memory") else "matte")
    # spine
    ic.rect(6, 3, 10, 28, c0, r=1, sh="cylx", mat="leather", seam="none")
    if not thin:
        for yy in (6, 24):
            ic.fill(ic.m_rect(6, yy, 10, yy + 1), c1 if it.hb(2) else c0, tone=3, seam="none")
        vol = 2 if i.endswith("_2") else 1
        for k in range(vol):
            ic.px(8, 13 + 2 * k, c1, tone=1)
    if i == "memory_diary":
        # torn pages sticking out + strap with clasp
        ic.poly([(24, 9), (29, 8), (28, 12), (24, 13)], c1, mat="paper", seam="shadow")
        ic.line(25, 10, 27, 10, c1, tone=3)
        ic.rect(19, 14, 27, 18, "#4a2e22", mat="leather")
        ic.rect(22, 14, 25, 18, BRASS, mat="metal", seam="none")
        ic.rect(11, 6, 21, 8, c1, tone=3, seam="none")
        return
    if thin:
        # paperback: cover art block + title lines
        ic.rect(10, 5, 22, 9, c1, sh="flat", seam="none")
        ic.fill(ic.m_rect(11, 6, 21, 7), c1, tone=4, seam="none")
        ic.ell(16, 17, 4.5, 4.5, c1, seam="none")
        ic.fill(ic.m_rect(10, 18, 22, 24), c0, tone=3, keep=True, seam="none")
        ic.fill(ic.m_rect(12, 25, 20, 26), c1, tone=2, seam="none")
        return
    # title plate + emblem
    ic.rect(11, 6, 22, 10, c1, sh="flat", seam="full")
    ic.fill(ic.m_rect(12, 7, 21, 8) & ((np.floor(ic.X) % 3) != 2), c1, tone=4, seam="none")
    em = BOOK_EMBLEM.get(skill)
    if em:
        rows = PICTO[em]
        w = max(len(r) for r in rows)
        ic.stamp(int(16.5 - w / 2), 13, rows, [c1, tone_hex(c1, 3), c1])
    ic.fill(ic.m_rect(12, 22, 21, 23), c1, tone=2, seam="none")
    # wear on a corner
    cx, cy = [(23, 3), (23, 26), (8, 26)][it.hb(3)]
    ic.px(cx, cy, c0, tone=0)


@shape("magazine")
def sh_magazine(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    ic.poly([(7, 4), (25, 3), (26, 28), (6, 28)], PAPER, mat="paper", dt=1)
    ic.poly([(6, 3), (24, 3), (25, 27), (5, 27)], c0, mat="plastic")
    ic.fill(ic.m_rect(7, 5, 23, 8), c1, tone=2, seam="none", keep=True)
    ic.fill(ic.m_rect(8, 6, 21, 7), c1, tone=4, seam="none", keep=True)
    if i == "magazine_crosswords":
        grid = ic.m_rect(8, 10, 23, 25)
        ic.fill(grid, PAPER, tone=1, seam="none", keep=True)
        lines = grid & (((np.floor(ic.X) - 8) % 3 == 0) | ((np.floor(ic.Y) - 10) % 3 == 0))
        ic.fill(lines, DARK, tone=2, seam="none")
        blk = grid & (ic.hashn(4) > 0.75) & ~lines
        ic.fill(blk, DARK, tone=3, seam="none")
    elif i == "comic_book":
        for (a, b, cc, d, col) in ((7, 10, 15, 17, c1), (16, 10, 23, 17, PAPER), (7, 18, 23, 25, c1)):
            ic.fill(ic.m_rect(a, b, cc, d), col, tone=1, seam="none")
        ic.ell(11, 13.5, 2, 2, PAPER, seam="none")
        ic.poly([(9, 24), (13, 19), (17, 24)], c0, seam="none")
        ic.pxs([(18, 12), (19, 12), (20, 13), (18, 14)], DARK, tone=3)
    else:
        ic.ell(15, 15, 4, 4.5, c1, seam="none")
        ic.poly([(8, 26), (10, 20), (20, 20), (22, 26)], c1, seam="none", dt=1)
        ic.fill(ic.m_rect(18, 11, 23, 12) | ic.m_rect(18, 13, 22, 14), PAPER, tone=1, seam="none")
    # curled corner
    ic.poly([(20, 27), (25, 27), (25, 22)], PAPER, tone=1, seam="shadow")


@shape("paper")
def sh_paper(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "toilet_paper":
        ic.rect(7, 9, 25, 25, c0, sh="cylx", mat="cloth", cont=0.9)
        ic.fill(ic.m_ell(16, 25, 9, 3), c0, "cloth", n=ic.n_cylx(16, 9), seam="none")
        ic.ell(16, 9, 9, 3, c0, sh="flat", tone=1, seam="shadow")
        ic.ell(16, 9, 3, 1.4, "#9a8a6a", sh="flat", tone=2, seam="full")
        ic.poly([(21, 22), (25, 21), (27, 29), (22, 30)], c0, mat="paper")
        ic.line(22, 25, 26, 25, c0, tone=3)
        return
    if i == "memory_note":
        F = Fr(16, 16, -8)
        ic.poly([F.pt(-9, -11), F.pt(9, -11), F.pt(10, 10), F.pt(-1, 12), F.pt(-9, 11)], c0, mat="paper")
        for k, (a, b) in enumerate(((-7, 6), (-7, 4), (-7, 7), (-7, 2))):
            pts = [F.pt(u, -6 + 4 * k + (1 if (u // 2) % 2 else 0)) for u in range(a, b + 1, 2)]
            ic.poly_line(pts, c1, tone=2)
        ic.ell(*F.pt(0, -11), 1.6, 1.6, "#8c3a3a", mat="plastic")
        return
    if i == "memory_document":
        ic.rect(6, 3, 26, 29, c0, mat="paper")
        ic.poly([(21, 3), (26, 3), (26, 8)], c0, tone=0, seam="none")
        ic.fill(ic.m_rect(9, 6, 20, 8), c1, tone=3, seam="none")
        for yy in (10, 13, 16, 19):
            ic.fill(ic.m_rect(9, yy, 23 - (yy % 3) * 2, yy + 1), DARK, tone=1, seam="none")
        ring = annulus(ic, 18.5, 24, 4, 2.6)
        ic.fill(ring | ic.m_rect(16, 23, 21, 25), c1, tone=2, seam="none")
        ic.rect(5, 2, 8, 9, STEEL, sh="cylx", mat="metal")
        ic.cut(ic.m_rect(6, 3, 7, 8))
        return
    # newspaper (folded)
    ic.poly([(5, 6), (26, 4), (27, 27), (6, 28)], c0, mat="paper")
    ic.fill(ic.m_rect(8, 7, 24, 10), c1, tone=2, seam="none", keep=True)
    ic.fill(ic.m_rect(8, 12, 15, 19), c0, tone=3, seam="none", keep=True)
    ic.fill(ic.m_rect(9, 13, 14, 16), c1, tone=1, seam="none", keep=True)
    for yy in range(12, 26, 2):
        ic.fill(ic.m_rect(17, yy, 25, yy + 1), c1, tone=1, seam="none", keep=True)
    for yy in range(21, 26, 2):
        ic.fill(ic.m_rect(8, yy, 15, yy + 1), c1, tone=1, seam="none", keep=True)
    ic.fill(ic.m_rect(16, 11, 17, 27), c0, tone=4, seam="none", keep=True)


@shape("letter")
def sh_letter(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(9, 4), (25, 5), (24, 18), (8, 17)], PAPER, mat="paper")
    for yy in (7, 10, 13):
        ic.line(11, yy, 22, yy + 1, c1, tone=2)
    ic.rect(4, 12, 28, 28, c0, mat="paper")
    ic.poly([(4, 12), (28, 12), (16, 21)], c0, tone=1, seam="full")
    ic.poly_line([(4, 28), (13, 20)], c0, tone=3)
    ic.poly_line([(27, 28), (19, 20)], c0, tone=3)
    ic.fill(ic.m_ell(16, 19.5, 2.2, 2.0), "#7a2e26", "plastic", n=ic.n_sph(16, 19.5, 2.2, 2.0))


@shape("photo")
def sh_photo(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = Fr(16, 16, 6)
    ic.poly([F.pt(-11, -12), F.pt(11, -12), F.pt(11, 13), F.pt(-11, 13)], c0, mat="paper")
    img = ic.m_poly([F.pt(-9, -10), F.pt(9, -10), F.pt(9, 6), F.pt(-9, 6)])
    ic.fill(img, c1, tone=1, seam="full")
    ic.fill(img & (ic.Y > F.pt(0, 0)[1] + 1), c1, tone=3, seam="none")
    ic.fill(ic.m_ell(*F.pt(-2, -2), 2.6, 3) & img, c1, tone=4, seam="none")
    ic.fill(ic.m_ell(*F.pt(-2, 5), 4.5, 3.5) & img, c1, tone=4, seam="none")
    ic.fill(ic.m_ell(*F.pt(4, -1), 2.2, 2.6) & img, c1, tone=4, seam="none")
    ic.fill(ic.m_ell(*F.pt(4, 5), 3.5, 3) & img, c1, tone=4, seam="none")
    crease = ic.m_line(*F.pt(-11, 2), *F.pt(11, -4))
    ic.fill(crease & ic.filled, c0, tone=0, seam="none")


# ------------------------------------------------------------------ melee (diagonal: grip bottom-left)
def _handle(ic, F, u0, u1, col, r=1.3, mat="wood", r1=None, **kw):
    if mat == "wood":
        kw.setdefault("grain", (F, 0.35))
    return dseg(ic, F, u0, u1, r, col, r1=r1, mat=mat, **kw)


def _wraps(ic, F, u0, u1, col, step=2.0, r=1.6, tone=3):
    u = u0
    while u <= u1:
        a = F.pt(u, -r)
        b = F.pt(u + 1.0, r)
        ic.fill(ic.m_line(a[0], a[1], b[0], b[1]) & ic.filled, col, tone=tone, seam="none")
        u += step


@shape("knife")
def sh_knife(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    F = D45(16, 16)
    if i == "scissors":
        for sgn in (1, -1):
            G = Fr(16, 16, -45 + sgn * 14)
            ic.poly([G.pt(-2, -1.1), G.pt(15, -0.6), G.pt(16.5, 0), G.pt(-2, 1.2)], c0, mat="metal")
            ic.fill(annulus(ic, *G.pt(-8.5, 0), 3.6, 1.8), c1, "plastic",
                    n=ic.n_sph(*G.pt(-8.5, 0), 3.6, 3.6))
            dseg(ic, G, -5.5, -1, 1.0, c1, mat="plastic")
        ic.px(16, 16, STEEL_L, tone=0)
        return
    if i == "meat_cleaver":
        _handle(ic, F, -17, -4, c1, r=1.6, mat="wood")
        ic.poly([(-5, -4), (14, -4), (15, -3), (15, 6.5), (-3, 6.5), (-5, 4)], c0, fr=F, mat="metal")
        ic.fill(ic.m_ell(10, -1, 1.3, 1.3, F), c0, tone=4, seam="none")
        ic.fill(ic.m_poly([(-3, 5.4), (15, 5.4), (15, 6.5), (-3, 6.5)], F), STEEL_L, tone=0, seam="none")
        for u in (-13, -8):
            ic.fill(ic.m_px([F.pt(u, 0)]), STEEL_L, tone=1, seam="none")
        return
    if i == "pocket_knife":
        dseg(ic, F, -14, -1, 2.6, c1, mat="plastic")
        for u in (-14.5, -1.5):
            dseg(ic, F, u - 0.6, u + 0.6, 2.6, STEEL, mat="metal")
        ic.fill(ic.m_px([F.pt(-8, -0.5)]), STEEL_L, tone=0, seam="none")
        ic.poly([(-1, -1.6), (9, -1.4), (13, 0.2), (9, 1.6), (-1, 1.6)], c0, fr=F, mat="metal")
        ic.fill(ic.m_line(*F.pt(0, 1.0), *F.pt(10, 1.0)) & ic.filled, STEEL_L, tone=0, seam="none")
        return
    hunting = i == "hunting_knife"
    hc = c1
    _handle(ic, F, -17, -5, hc, r=1.8 if hunting else 1.5, mat="wood" if hunting else "plastic")
    if hunting:
        ic.poly([(-5, -3.6), (-3.5, -3.6), (-3.5, 3.6), (-5, 3.6)], BRASS, fr=F, mat="metal")
        blade = [(-3.5, -1.9), (9, -1.9), (12, -0.6), (17, 0.4), (12, 2.6), (-3.5, 2.4)]
    else:
        ic.poly([(-5, -2.1), (-3.8, -2.1), (-3.8, 2.1), (-5, 2.1)], DARK, fr=F, mat="metal")
        blade = [(-3.8, -1.5), (11, -1.5), (17, -0.3), (13, 1.6), (-3.8, 1.9)]
    ic.poly(blade, c0, fr=F, mat="metal")
    edge = ic.m_poly(blade, F) & ~nb(ic.m_poly(blade, F), 1, 1)
    ic.fill(edge & ic.m_poly(blade, F), STEEL_L, tone=0, seam="none")
    for u in (-14, -9):
        ic.fill(ic.m_px([F.pt(u, -0.2)]), STEEL_L, tone=1, seam="none")


@shape("machete")
def sh_machete(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    if it.id == "sickle":
        # crescent blade opening to the lower right, short handle bottom-left
        blade = ic.m_ell(17, 13, 11, 10.5) & ~ic.m_ell(20, 16.5, 10, 9.8) & (ic.Y < 21) & \
            ~((ic.X < 10) & (ic.Y > 17))
        ic.fill(blade, c0, "metal", n=ic.n_sph(17, 13, 11, 10.5))
        inner = blade & ~nb(blade, 1, 1)
        ic.fill(inner, STEEL_L, tone=0, seam="none")
        ic.seg(10, 18.5, 7.5, 20.5, 1.4, STEEL, mat="metal")
        ic.seg(7.5, 20.5, 3, 27.5, 1.8, c1, r1=1.6, mat="wood", grain=(Fr(0, 0, 120), 0.3))
        return
    _handle(ic, F, -17, -7, c1, r=1.8, mat="plastic")
    for u in (-15, -11):
        ic.fill(ic.m_px([F.pt(u, -0.3)]), STEEL_L, tone=1, seam="none")
    blade = [(-7, -2.2), (12, -2.4), (16, -1.6), (18, 0.6), (15, 3.2), (-7, 2.4)]
    ic.poly(blade, c0, fr=F, mat="metal")
    m = ic.m_poly(blade, F)
    ic.fill(m & ~nb(m, 1, 1), STEEL_L, tone=0, seam="none")
    ic.fill(m & (ic.hashn(21) > 0.9), RUST, tone=2, seam="none")


@shape("axe")
def sh_axe(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    F = D45(16, 16)
    hcol = WOOD_L if i == "fire_axe" else c1
    short = i == "hatchet"
    u0 = -13 if short else -18
    _handle(ic, F, u0, 15, hcol, r=1.4, r1=1.25)
    if i == "stone_axe":
        head = [(6, -2), (9, -3.5), (13, -9), (16, -8), (15, -2), (15, 2.5), (8, 2.5)]
        ic.poly(head, c0, fr=F, mat="stone", sh="sph")
        _wraps(ic, F, 6.5, 14.5, ROPE, step=2.0, r=2.6, tone=2)
        ic.fill(ic.m_px([F.pt(14, -7), F.pt(11, -6)]), c0, tone=0, seam="none")
        return
    if short:
        head = [(7, -2.2), (12, -2.2), (14, -8), (12, -9.5), (6, -8.5), (7, -4)]
        back = [(7, -2.2), (12, -2.2), (12, 2.6), (7, 2.6)]
    else:
        head = [(8, -2.2), (14, -2.2), (17, -9.5), (14.5, -11), (6, -10), (8, -4.5)]
        back = [(8, -2.2), (14, -2.2), (14, 3.0), (8, 3.0)]
    ic.poly(head, c0, fr=F, mat="metal" if i != "fire_axe" else "plastic")
    ic.poly(back, c0, fr=F, mat="metal" if i != "fire_axe" else "plastic", seam="none")
    if i == "fire_axe":
        ic.poly([(8.5, 3), (13.5, 3), (11.5, 9.5), (10.5, 9.5)], c1, fr=F, mat="metal")
    # bright cutting edge
    hm = ic.m_poly(head, F)
    U, V = F.loc(ic.X, ic.Y)
    edge = hm & ~nb(hm, -1, -1) & (V < -5)
    ic.fill(edge, STEEL_L if i != "fire_axe" else c1, tone=0, seam="none")


@shape("pickaxe")
def sh_pickaxe(ic, it):
    """Pick on a long haft: a crescent head across the handle end (v0.4)."""
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    stone = it.id == "stone_pickaxe"
    _handle(ic, F, -18, 14 if not stone else 12, c1, r=1.4, r1=1.25)
    if stone:
        head = [(7.5, -9.5), (11, -6), (12.8, -1.8), (12.8, 2.2), (11, 6.5), (8, 9.5),
                (7.2, 7.8), (9.2, 3.2), (9.6, 0), (9.2, -3.2), (6.8, -7.8)]
        ic.poly(head, c0, fr=F, mat="stone", sh="sph")
        _wraps(ic, F, 8.0, 12.5, ROPE, step=2.0, r=2.4, tone=2)
        return
    head = [(9.5, -13), (13, -8), (15.6, -2.6), (15.6, 2.6), (13, 8), (9.5, 13),
            (8.6, 12), (10.6, 7.4), (12.2, 2.4), (12.2, -2.4), (10.6, -7.4), (8.6, -12)]
    ic.poly(head, c0, fr=F, mat="metal")
    ic.poly([(11.6, -2.8), (15.8, -2.8), (15.8, 2.8), (11.6, 2.8)], c0, fr=F, mat="metal", seam="none")
    # bright worn tips
    hm = ic.m_poly(head, F)
    U, V = F.loc(ic.X, ic.Y)
    ic.fill(hm & (np.abs(V) > 10.2), STEEL_L, tone=0, seam="none")


@shape("hammer")
def sh_hammer(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    if it.id == "sledgehammer":
        _handle(ic, F, -18, 12, c1, r=1.3)
        ic.poly([(8, -8), (16, -8), (16.5, 7), (7.5, 7)], c0, fr=F, mat="metal")
        ic.fill(ic.m_poly([(8, -8), (16, -8), (16, -6.5), (8, -6.5)], F), c0, tone=0, seam="none")
        ic.fill(ic.m_poly([(8, 5.5), (16.5, 5.5), (16.5, 7), (7.5, 7)], F), c0, tone=4, seam="none")
        return
    _handle(ic, F, -16, 12, c1, r=1.6, mat="wood")
    dseg(ic, F, -16, -9, 1.9, DARK, mat="rubber")
    # head: striking face toward -v (upper left), claw toward +v
    ic.poly([(9, -9.5), (14, -9.5), (14, -2), (15, 2.5), (9, 2.5), (9.5, -2)], c0, fr=F, mat="metal")
    ic.poly([(9, -11), (14.5, -11), (14.5, -9), (9, -9)], c0, fr=F, mat="metal", seam="none", dt=-1)
    claw = [(10, 2), (14.5, 2), (16, 6), (17, 10), (14.5, 7.5), (12.5, 5), (11.5, 7.5), (10, 4)]
    ic.poly(claw, c0, fr=F, mat="metal")


@shape("crowbar")
def sh_crowbar(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    dseg(ic, F, -16, 11, 1.3, c0, mat="plastic")
    U, V = F.loc(ic.X, ic.Y)
    cu, cv = 11.0, -4.0
    rr = np.sqrt((U - cu) ** 2 + (V - cv) ** 2)
    hook = (rr <= 5.3) & (rr >= 2.7) & (U >= cu - 0.3)
    hook |= (rr <= 5.3) & (rr >= 2.7) & (U < cu) & (V < cv) & (U > cu - 3)
    ic.fill(hook, c0, "plastic", n=F.vec((U - cu) / rr * 0.9, (V - cv) / rr * 0.9))
    # flat claw end
    ic.poly([(-16, -1.4), (-19, -2.5), (-20, -1), (-17.5, 1.4)], c0, fr=F, mat="plastic")
    ic.fill(ic.m_line(*F.pt(-19.5, -1.5), *F.pt(-18, 0.5)) & ic.filled, OUT, tone=2, seam="none")
    worn = ic.filled & ((U > 11) & (rr > 2) & (V < -4.5) | (U < -16))
    ic.fill(worn, c1, "metal", n=F.vec(np.zeros_like(U), (V) / 1.5), seam="none")


@shape("bat")
def sh_bat(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    dseg(ic, F, -16, 17, 1.1, c0, r1=3.0, mat="wood", grain=(F, 0.3))
    ic.ell(*F.pt(-17.5, 0), 2.1, 2.1, c0, mat="wood")
    dseg(ic, F, -16, -7, 1.35, c1, r1=1.6, mat="cloth", seam="none")
    _wraps(ic, F, -15.5, -8, c1, step=2.0, r=1.8, tone=4)
    U, V = F.loc(ic.X, ic.Y)
    st = ic.filled & (U > 6) & (ic.hashn(13) > 0.82)
    ic.fill(st, BLOOD, tone=3, seam="none")
    if it.id == "spiked_bat":
        for u in (3, 7, 11, 15):
            for v in (-3.6, 3.6):
                ic.seg(*F.pt(u, v * 0.55), *F.pt(u, v), 0.5, STEEL, mat="metal")


@shape("golf_club")
def sh_golf_club(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    dseg(ic, F, -17, 14, 0.75, c0, mat="metal")
    dseg(ic, F, -17, -7, 1.6, c1, r1=1.25, mat="rubber")
    _wraps(ic, F, -16, -8, c1, step=2.0, r=1.7, tone=4)
    ic.poly([(13, -1.0), (16, -1.0), (17.5, 0.5), (17.5, 4.5), (15.5, 5.0), (14, 1.5)], c0, fr=F,
            mat="metal")
    ic.fill(ic.m_poly([(15.5, 3.6), (17.5, 3.4), (17.5, 4.5), (15.5, 5.0)], F), c0, tone=4, seam="none")


@shape("shovel")
def sh_shovel(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    if it.id == "garden_hoe":
        _handle(ic, F, -18, 13, c1, r=1.25)
        ic.poly([(11, -1.2), (14, -1.2), (14, 9), (11, 9)], c0, fr=F, mat="metal")
        ic.poly([(9, 7), (16.5, 7), (16.5, 9.5), (9, 9.5)], c0, fr=F, mat="metal")
        return
    _handle(ic, F, -14, 6, c1, r=1.25)
    # D-grip
    ic.fill(annulus(ic, *F.pt(-17, 0), 3.0, 1.5), DARK, "plastic", n=ic.n_sph(*F.pt(-17, 0), 3, 3))
    dseg(ic, F, 4, 8, 1.6, c0, mat="metal")
    blade = [(7, -4.5), (16, -4.8), (19, -2), (20, 0), (19, 2), (16, 4.8), (7, 4.5)]
    ic.poly(blade, c0, fr=F, mat="metal", sh="cyly")
    m = ic.m_poly(blade, F)
    ic.fill(m & (ic.hashn(17) > 0.88), SOIL, tone=2, seam="none")
    ic.fill(ic.m_line(*F.pt(8, 0), *F.pt(16, 0)) & m, c0, tone=3, seam="none")


@shape("pipe")
def sh_pipe(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    if it.id == "police_baton":
        dseg(ic, F, -17, 16, 1.5, c0, mat="rubber", cont=1.2)
        dseg(ic, F, -17, -8, 1.8, c0, mat="rubber", dt=1)
        _wraps(ic, F, -16, -9, c0, step=2.0, r=1.9, tone=4)
        ic.poly([(-6, 1.2), (-4, 1.2), (-4, 7.5), (-6, 7.5)], c0, fr=F, mat="rubber")
        ic.ell(*F.pt(-5, 7.5), 1.6, 1.6, c1, mat="metal")
        return
    dseg(ic, F, -17, 17, 1.7, c0, mat="metal")
    for u in (-17, 9):
        dseg(ic, F, u, u + 4, 2.4, c1, mat="metal", cap=False)
    _wraps(ic, F, -16.5, -14, c1, step=1.0, r=2.2, tone=4)
    U, V = F.loc(ic.X, ic.Y)
    ic.fill(ic.filled & (ic.hashn(23) > 0.86) & (U > -8), RUST, tone=2, seam="none")


@shape("wrench")
def sh_wrench(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "lug_wrench":
        for ang in (-45, 45):
            G = Fr(16, 16, ang)
            dseg(ic, G, -14, 14, 1.4, c0, mat="metal")
        for ang, u in ((-45, 14), (-45, -14), (45, 14), (45, -14)):
            G = Fr(16, 16, ang)
            dseg(ic, G, u - 2.5 if u > 0 else u, u if u > 0 else u + 2.5, 2.2, c0, mat="metal", cap=False)
            ic.fill(ic.m_ell(*G.pt(u, 0), 1.0, 1.0), c1, tone=4, seam="none")
        ic.ell(16, 16, 2.6, 2.6, c0, mat="metal")
        return
    if i == "can_opener":
        # butterfly-type opener: two handles, steel head with cutting wheel and wing key
        for v, d in ((-2.2, 0), (2.2, 1)):
            G = Fr(16, 16, -45 + (8 if v > 0 else -8))
            dseg(ic, G, -17, -2, 1.5, c1, mat="plastic", dt=d)
        F = D45(16, 16)
        ic.poly([(-3, -4), (7, -4), (8, 4), (-3, 4)], c0, fr=F, mat="metal")
        ic.fill(ic.m_ell(*F.pt(2, 0), 1.2, 1.2), c0, tone=4, seam="none")
        cx, cy = F.pt(8, 3)
        wheel = ic.m_ell(cx, cy, 3.0, 3.0)
        ic.fill(wheel, STEEL_L, "metal", n=ic.n_sph(cx, cy, 3.0, 3.0))
        ic.fill(wheel & ~ic.m_ell(cx, cy, 2.2, 2.2) & ((ic.PX + ic.PY) % 2 == 0), STEEL, tone=4, seam="none")
        kx, ky = F.pt(9, -6)
        ic.seg(*F.pt(5, -3), kx, ky, 0.9, c0, mat="metal")
        ic.poly([(7, -5), (12, -9), (13, -7.5), (10, -5)], c0, fr=F, mat="metal")
        ic.poly([(7, -5), (5, -10), (6.5, -11), (9.5, -6.5)], c0, fr=F, mat="metal")
        return
    if i == "car_jack":
        ic.rect(4, 25, 28, 28, c0, mat="metal")
        ic.rect(12, 5, 20, 7, c0, mat="metal")
        for a, b in (((16, 25), (7, 16)), ((7, 16), (16, 7)), ((16, 25), (25, 16)), ((25, 16), (16, 7))):
            ic.seg(a[0], a[1], b[0], b[1], 1.3, c0, mat="metal")
        ic.seg(4, 16, 28, 16, 0.8, c1, mat="metal")
        ic.ell(6, 16, 1.8, 1.8, c1, mat="metal")
        ic.ell(25, 16, 1.8, 1.8, c0, mat="metal")
        return
    # open-end / adjustable wrench
    F = D45(16, 16)
    dseg(ic, F, -14, 10, 1.8, c0, mat="metal")
    for u0 in (-17,):
        ic.fill(annulus(ic, *F.pt(-15, 0), 3.4, 1.7), c0, "metal", n=ic.n_sph(*F.pt(-15, 0), 3.4, 3.4))
    head = ic.m_ell(*F.pt(12, 0), 4.6, 4.6) & ~ic.m_poly([(12, -1.7), (19, -2.2), (19, 2.2), (12, 1.7)], F)
    ic.fill(head, c0, "metal", n=ic.n_sph(*F.pt(12, 0), 4.6, 4.6))
    if len(it.cols) > 1:
        dseg(ic, F, -10, 3, 1.85, c1, mat="rubber", seam="none")


@shape("screwdriver")
def sh_screwdriver(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    if it.id == "pen":
        dseg(ic, F, -16, 12, 1.25, c0, mat="plastic")
        dseg(ic, F, 12, 16, 1.0, STEEL, r1=0.3, mat="metal")
        dseg(ic, F, -17, -14, 1.4, c0, mat="plastic", dt=1)
        ic.poly([(-14, -1.2), (-6, -1.2), (-6, -3), (-14, -3)], c0, fr=F, mat="plastic")
        return
    dseg(ic, F, -17, -3, 2.6, c0, r1=2.2, mat="plastic")
    for u in (-14, -11, -8):
        ic.fill(ic.m_line(*F.pt(u, -2), *F.pt(u, 2)) & ic.filled, c0, tone=3, seam="none")
    dseg(ic, F, -3, 15, 0.8, c1, mat="metal")
    ic.poly([(14, -1.3), (17.5, -0.5), (17.5, 0.5), (14, 1.3)], c1, fr=F, mat="metal")


@shape("saw")
def sh_saw(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = Fr(16, 16, -20)
    blade = [(-6, -5), (16, -2.0), (16, 2.2), (-6, 6)]
    ic.poly(blade, c0, fr=F, mat="metal")
    U, V = F.loc(ic.X, ic.Y)
    bm = ic.m_poly(blade, F)
    teeth = ic.m_poly([(-6, 5), (16, 1.2), (16, 3.6), (-6, 7.5)], F) & ~bm & \
        ((np.floor(U) % 2) == 0)
    ic.fill(teeth, c0, tone=2, seam="none")
    ic.fill(bm & (V < -2.0 + (U + 6) * 0) & (V < -4 + (U + 6) * 0.13 + 1), c0, tone=1, seam="none")
    hand = [(-15, -7), (-5, -7), (-4, 8), (-13, 8), (-15, 2)]
    ic.poly(hand, c1, fr=F, mat="wood", grain=(F, 0.3))
    ic.fill(ic.m_ell(-10, 0.5, 2.6, 3.4, F), c1, tone=4, seam="none")
    ic.cut(ic.m_ell(-10, 0.5, 1.8, 2.6, F))
    for v in (-4, 5):
        ic.fill(ic.m_px([F.pt(-5.5, v)]), BRASS, tone=1, seam="none")


@shape("spear")
def sh_spear(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    F = D45(16, 16)
    if i == "pitchfork":
        _handle(ic, F, -19, 7, c1, r=1.2)
        ic.poly([(6, -4.5), (9, -4.5), (9, 4.5), (6, 4.5)], c0, fr=F, mat="metal")
        for v in (-4, 0, 4):
            dseg(ic, F, 8, 19, 0.65, c0, r1=0.35, v=v, mat="metal")
        return
    if i == "spear_knife":
        c2 = it.c(2, IRON)
        _handle(ic, F, -19, 9, c0, r=1.25)
        ic.poly([(6, -1.4), (15, -1.4), (19.5, 0), (15, 1.6), (6, 1.6)], c1, fr=F, mat="metal")
        dseg(ic, F, 4, 9, 1.7, c2, mat="cloth")
        _wraps(ic, F, 4, 9, c2, step=1.5, r=1.8, tone=4)
        return
    # sharpened, fire-hardened stick lashed
    _handle(ic, F, -19, 12, c0, r=1.3)
    dseg(ic, F, 12, 19.5, 1.3, c0, r1=0.2, mat="wood")
    U, V = F.loc(ic.X, ic.Y)
    ic.fill(ic.filled & (U > 15), SOIL, tone=2, seam="none")
    dseg(ic, F, 6, 10, 1.6, c1, mat="cloth")
    _wraps(ic, F, 6, 10, c1, step=1.5, r=1.7, tone=4)


@shape("plank_nails")
def sh_plank_nails(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    ic.poly([(-18, -2.2), (17, -2.6), (17, 2.6), (-18, 2.2)], c0, fr=F, mat="wood", grain=(F, 0.4))
    ic.poly([(-18, -2.2), (-11, -2.2), (-11, 2.2), (-18, 2.2)], CLOTH, fr=F, mat="cloth", seam="none")
    _wraps(ic, F, -17.5, -12, CLOTH, step=2, r=2.5, tone=4)
    for k, u in enumerate((2, 7, 11, 15)):
        side = -1 if k % 2 == 0 else 1
        a = F.pt(u, side * 2.2)
        b = F.pt(u + (1 if k % 2 else -1), side * 6.5)
        ic.seg(a[0], a[1], b[0], b[1], 0.55, c1, mat="metal")
    U, V = F.loc(ic.X, ic.Y)
    ic.fill(ic.filled & (U > 3) & (ic.hashn(31) > 0.85) & (ic.rid == ic._r(c0)), BLOOD, tone=3, seam="none")


@shape("frying_pan")
def sh_frying_pan(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    dseg(ic, F, -18, -6, 1.5, c1, mat="wood")
    dseg(ic, F, -7, -3, 1.1, c0, mat="metal")
    cx, cy = F.pt(5, 0)
    ic.ell(cx, cy, 10, 10, c0, mat="metal", p=2.5)
    ic.fill(ic.m_ell(cx, cy, 8, 8), c0, tone=3, seam="none")
    ic.fill(ic.m_ell(cx + 0.6, cy + 0.6, 7.4, 7.4), c0, tone=4, seam="none")
    ic.fill(ic.m_ell(cx - 3, cy - 3, 2.0, 1.2), c0, tone=2, seam="none")


# ------------------------------------------------------------------ firearms (side view, muzzle right)
@shape("pistol")
def sh_pistol(ic, it):
    c0, c1 = it.c(0), it.c(1)
    # grip (raked back)
    ic.poly([(9, 13), (17, 13), (15, 26), (7, 26), (6, 24)], c1, mat="rubber", noise=0.18)
    ic.fill(ic.m_rect(6, 25, 15, 27), c0, "metal", tone=3)
    # frame + trigger guard
    ic.rect(10, 13, 28, 16, c1, mat="plastic", sh="cyly")
    guard = ic.m_rect(16, 15, 23, 20, r=1.5) & ~ic.m_rect(17, 15, 22, 19)
    ic.fill(guard, c1, "plastic", n=None)
    ic.line(19, 16, 19, 18, DARK, tone=3)
    # slide
    ic.rect(8, 8, 29, 13, c0, mat="metal", sh="cyly")
    ic.fill(ic.m_rect(9, 9, 13, 12) & ((np.floor(ic.X) % 2) == 0), c0, tone=4, seam="none")
    ic.fill(ic.m_rect(18, 9, 22, 11), OUT, tone=2, seam="none")
    ic.pxs([(27, 7), (9, 7), (10, 7)], c0, tone=2, seam="none")
    ic.px(28, 10, OUT, tone=2)


@shape("revolver")
def sh_revolver(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(8, 13), (14, 14), (13, 26), (7, 26), (5, 23)], c1, mat="wood", grain=(Fr(10, 20, 100), 0.3))
    ic.rect(15, 9, 30, 12, c0, mat="metal", sh="cyly")
    ic.rect(16, 12, 25, 13, c0, mat="metal", dt=1)
    ic.rect(9, 9, 16, 16, c0, mat="metal")
    guard = ic.m_rect(12, 15, 19, 20, r=1.8) & ~ic.m_rect(13, 15, 18, 19)
    ic.fill(guard, c0, "metal")
    ic.line(15, 16, 15, 18, OUT, tone=2)
    ic.rect(12, 8, 20, 16, c0, r=1.2, mat="metal", sh="cyly")
    for x in (13, 15, 17):
        ic.fill(ic.m_rect(x, 9, x + 1, 15), c0, tone=4, seam="none")
    ic.poly([(9, 9), (11, 9), (9, 6), (8, 6.5)], c0, mat="metal")
    ic.px(29, 8, c0, tone=2, seam="none")


def _stock(ic, x0, x1, top0, top1, bot0, bot1, col, grain=True):
    pts = [(x0, top0), (x1, top1), (x1, bot1), (x0, bot0)]
    kw = {"grain": (Fr(16, 16, 0), 0.35)} if grain else {}
    ic.poly(pts, col, mat="wood" if grain else "plastic", **kw)


@shape("shotgun")
def sh_shotgun(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "pipe_shotgun":
        metal, wood = c0, c1
        ic.poly([(1, 14), (12, 13), (12, 17.5), (2, 20.5), (1, 20)], wood, mat="wood", grain=(Fr(0, 0, 5), 0.4))
        ic.rect(11, 12, 15, 17, metal, mat="metal", dt=1)
        ic.rect(14, 12.5, 31, 15.5, metal, mat="metal", sh="cyly")
        for x in (17, 25):
            ic.rect(x, 11.5, x + 2, 16.5, DARK, mat="rubber", sh="cyly")
        ic.seg(13, 17, 12.5, 20, 0.7, metal, mat="metal")
        U = ic.X
        ic.fill(ic.filled & (U > 20) & (U < 24) & (ic.hashn(7) > 0.7), "#6c3c24", tone=2, seam="none")
        return
    if it.id == "double_barrel_shotgun":
        wood, metal = c0, c1
        ic.poly([(1, 14), (9, 12.5), (12, 13), (12, 16), (9, 17), (2, 20.5), (1, 20)], wood, mat="wood",
                grain=(Fr(0, 0, 10), 0.35))
        ic.rect(11, 11, 15, 16, metal, mat="metal")
        ic.rect(14, 10, 31, 12, metal, mat="metal", sh="cyly")
        ic.rect(14, 12, 31, 14, metal, mat="metal", sh="cyly")
        ic.rect(15, 14, 23, 16, wood, mat="wood", r=0.8)
        guard = ic.m_rect(10, 15, 15, 19, r=1.5) & ~ic.m_rect(11, 15, 14, 18)
        ic.fill(guard, metal, "metal")
        ic.pxs([(12, 9), (13, 10)], metal, tone=1, seam="none")
        return
    metal, wood = c0, c1
    ic.poly([(1, 14), (8, 12), (10, 12.5), (10, 16), (8, 16.5), (2, 20.5), (1, 20)], wood, mat="wood",
            grain=(Fr(0, 0, 10), 0.35))
    ic.fill(ic.m_rect(1, 14, 2, 21), DARK, "rubber", tone=3)
    ic.rect(9, 11, 16, 16, metal, mat="metal")
    ic.rect(15, 11, 31, 13, metal, mat="metal", sh="cyly")
    ic.rect(15, 13, 28, 15, metal, mat="metal", sh="cyly", dt=1)
    ic.rect(18, 13, 25, 16, wood, mat="wood", r=0.8)
    for x in (19, 21, 23):
        ic.fill(ic.m_rect(x, 14, x + 1, 16), wood, tone=4, seam="none")
    guard = ic.m_rect(10, 15, 15, 19, r=1.5) & ~ic.m_rect(11, 15, 14, 18)
    ic.fill(guard, metal, "metal")
    ic.px(30, 10, metal, tone=1, seam="none")


@shape("rifle")
def sh_rifle(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "assault_rifle":
        dark, furn = c0, c1
        ic.poly([(1, 13), (9, 12), (9, 17), (2, 19), (1, 19)], furn, mat="plastic")
        ic.fill(ic.m_rect(1, 13, 2, 20), DARK, tone=3)
        ic.rect(8, 11, 19, 16, dark, mat="metal")
        ic.poly([(9, 16), (12, 16), (11, 21), (8, 21)], dark, mat="rubber")
        ic.poly([(13, 16), (17, 16), (20, 24), (16, 25.5)], dark, mat="metal")
        ic.rect(18, 11, 26, 15, furn, mat="plastic", sh="cyly")
        for x in (19, 21, 23):
            ic.fill(ic.m_rect(x, 12, x + 1, 14), furn, tone=4, seam="none")
        ic.rect(25, 12, 31, 13.5, dark, mat="metal", sh="cyly")
        ic.rect(9, 8, 18, 10, dark, mat="metal")
        ic.pxs([(30, 10), (30, 11)], dark, tone=2, seam="none")
        return
    if i == "rifle_308":
        dark, furn = c0, c1
        ic.poly([(1, 13), (9, 12), (9, 17), (2, 19), (1, 19)], furn, mat="plastic")
        ic.fill(ic.m_rect(1, 13, 2, 20), DARK, tone=3)
        ic.rect(8, 11, 19, 16, dark, mat="metal")
        ic.poly([(10, 16), (13, 16), (12, 21), (9, 21)], furn, mat="plastic")
        ic.poly([(14, 16), (18, 16), (19, 23), (15, 23)], dark, mat="metal")
        ic.rect(18, 11, 26, 15, furn, mat="plastic", sh="cyly")
        for x in (19, 21, 23):
            ic.fill(ic.m_rect(x, 12, x + 1, 14), furn, tone=4, seam="none")
        ic.rect(25, 12, 31, 13.5, dark, mat="metal", sh="cyly")
        ic.rect(10, 9, 15, 11, dark, mat="metal")
        ic.pxs([(25, 10), (25, 11)], dark, tone=2, seam="none")
        return
    wood, metal = c0, c1
    if i == "hunting_rifle_308":
        ic.poly([(1, 14), (10, 13), (13, 14), (24, 14), (24, 16.5), (13, 17), (10, 16.5), (3, 20.5),
                 (1, 20.5)], wood, mat="wood", grain=(Fr(0, 0, 5), 0.35))
        ic.fill(ic.m_rect(1, 14, 2, 21), DARK, tone=3)
        ic.rect(11, 11.5, 20, 14.5, metal, mat="metal", sh="cyly")
        ic.rect(19, 12, 31, 14, metal, mat="metal", sh="cyly")
        guard = ic.m_rect(12, 16, 17, 20, r=1.5) & ~ic.m_rect(13, 16, 16, 19)
        ic.fill(guard, metal, "metal")
        # scope
        ic.rect(11, 7, 22, 10, metal, mat="metal", sh="cyly")
        ic.rect(9, 6, 12, 11, metal, mat="metal", sh="cyly", r=0.8)
        ic.rect(21, 6, 24, 11, metal, mat="metal", sh="cyly", r=0.8)
        ic.pxs([(14, 10), (19, 10)], metal, tone=3)
        ic.fill(ic.m_rect(23, 7, 24, 10), GLASS, tone=0, seam="none")
        ic.seg(16, 12, 17.5, 14.5, 0.6, metal, mat="metal")
        return
    # rifle_22: slim sporter, no scope
    ic.poly([(2, 14), (10, 13), (13, 14), (25, 14), (25, 16), (13, 16.5), (10, 16), (3, 19.5),
             (2, 19.5)], wood, mat="wood", grain=(Fr(0, 0, 5), 0.35))
    ic.rect(11, 12, 20, 14.5, metal, mat="metal", sh="cyly")
    ic.rect(19, 12.5, 30, 14, metal, mat="metal", sh="cyly")
    ic.rect(14, 16, 17, 19, metal, mat="metal")
    guard = ic.m_rect(10, 16, 14, 19, r=1.2) & ~ic.m_rect(11, 16, 13, 18)
    ic.fill(guard, metal, "metal")
    ic.pxs([(29, 11), (12, 11)], metal, tone=2, seam="none")
    ic.seg(16, 11.5, 17, 10.5, 0.6, metal, mat="metal")


@shape("magazine_gun")
def sh_magazine_gun(ic, it):
    c0, c1 = it.c(0, GUNMETAL), it.c(1, BRASS)
    F = Fr(16, 16, 12)
    ic.poly([(-4, -12), (4, -12), (5, 12), (-5, 12)], c0, fr=F, mat="metal")
    ic.ell(*F.pt(0, -12), 3.6, 1.6, c1, mat="metal")
    ic.poly([(-6, 11), (6, 11), (6, 14), (-6, 14)], c0, fr=F, mat="plastic", dt=1)
    ic.fill(ic.m_rect(-1, -8, 1, 8, fr=F), c0, tone=4, seam="none")


@shape("smg")
def sh_smg(ic, it):
    c0, c1 = it.c(0, GUNMETAL), it.c(1, DARK)
    ic.rect(2, 10, 5, 18, c0, mat="metal")
    ic.rect(4, 11, 10, 12.5, c0, mat="metal", sh="cyly")
    ic.rect(9, 9, 22, 14, c0, mat="metal", sh="cyly")
    ic.rect(21, 10.5, 30, 12.5, c0, mat="metal", sh="cyly")
    ic.rect(12, 14, 15.5, 26, c1, mat="metal", dt=1)
    ic.poly([(17, 14), (21, 14), (20.5, 21), (16.5, 21)], c1, mat="rubber")
    ic.pxs([(20, 8), (10, 8), (29, 9)], c0, tone=2, seam="none")
    ic.fill(ic.m_rect(10, 10, 20, 11) & ((np.floor(ic.X) % 2) == 0), c0, tone=4, seam="none")


@shape("crossbow")
def sh_crossbow(ic, it):
    wood, metal = it.c(0), it.c(1, STEEL)
    ic.line(21, 4, 12, 15, "#c8bc9a", tone=1)
    ic.line(21, 28, 12, 17, "#c8bc9a", tone=1)
    ic.poly([(1, 15), (9, 14), (26, 14.5), (26, 17.5), (9, 18), (3, 22), (1, 22)], wood, mat="wood",
            grain=(Fr(0, 0, 5), 0.35))
    ic.seg(24, 16, 21, 4, 1.2, metal, r1=0.8, mat="metal")
    ic.seg(24, 16, 21, 28, 1.2, metal, r1=0.8, mat="metal")
    ic.rect(11, 18, 13, 22, DARK, mat="metal")
    ic.seg(13, 13.5, 29, 13.5, 0.55, STEEL_L, mat="metal")
    ic.pxs([(30, 13)], STEEL_L, tone=1, seam="none")


@shape("bolts")
def sh_bolts(ic, it):
    shaft, fl = it.c(0, "#8a7a5a"), it.c(1, "#7a3a2e")
    for k, (y, x0) in enumerate(((11, 4), (16, 2), (21, 5))):
        ic.seg(x0, y, x0 + 23, y - 3, 0.75, shaft, mat="wood")
        ic.poly([(x0 + 22, y - 4.6), (x0 + 27, y - 3.6), (x0 + 22, y - 1.4)], STEEL, mat="metal")
        ic.poly([(x0, y - 2), (x0 + 5, y - 1.6), (x0 + 5, y + 0.4), (x0, y + 1.5)], fl, mat="cloth")


# ------------------------------------------------------------------ ammo
def _cartridge(ic, x, ybase, h, w, tip_col, kind="pistol"):
    """standing cartridge, x = left px, ybase = bottom row (exclusive)."""
    case_top = ybase - h
    ic.rect(x, case_top, x + w, ybase, BRASS, sh="cylx", mat="metal")
    ic.fill(ic.m_rect(x, ybase - 1, x + w, ybase), BRASS, tone=4, seam="none")
    cx = x + w / 2
    if kind == "rifle":
        ic.poly([(x, case_top), (x + w, case_top), (cx + 0.8, case_top - 2), (cx - 0.8, case_top - 2)],
                BRASS, mat="metal", sh="cylx", seam="none")
        ic.poly([(cx - 1.0, case_top - 2), (cx + 1.0, case_top - 2), (cx + 0.5, case_top - 5.5),
                 (cx - 0.5, case_top - 5.5)], tip_col, mat="metal", sh="cylx")
    elif kind == "round":
        ic.ell(cx, case_top, w / 2, 2.5, tip_col, mat="metal", k=1.0)
    else:
        ic.ell(cx, case_top, w / 2, 2.8, tip_col, mat="metal")
        ic.fill(ic.m_rect(x, case_top, x + w, case_top + 1), tip_col, tone=3, seam="none")


@shape("ammo_box")
def sh_ammo_box(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    # box (3/4 view)
    ic.poly([(3, 15), (21, 15), (21, 28), (3, 28)], c0, mat="paper", cont=0.9)
    ic.poly([(3, 15), (7, 11), (25, 11), (21, 15)], c0, tone=1, seam="none")
    ic.poly([(21, 15), (25, 11), (25, 24), (21, 28)], c0, tone=3, seam="none")
    ic.fill(ic.m_rect(3, 19, 21, 24), c1, tone=2, seam="none")
    ic.fill(ic.m_rect(5, 21, 13, 22), c1, tone=0, seam="none")
    # cartridges standing in front-right
    tips = {"ammo_9mm": (COPPER, "pistol", 7, 3), "ammo_38": ("#8a8c8a", "round", 7, 3),
            "ammo_308": (COPPER, "rifle", 9, 3), "ammo_22": ("#8a8c8a", "round", 6, 2),
            "ammo_556": ("#7a7c74", "rifle", 8, 2)}
    tip, kind, h, w = tips.get(i, (COPPER, "pistol", 7, 3))
    xs = (16, 20, 24) if w == 3 else (17, 20, 23, 26)
    for k, x in enumerate(xs):
        _cartridge(ic, x, 30 - (k % 2), h, w, tip, kind)


@shape("shells")
def sh_shells(ic, it):
    c0, c1 = it.c(0), it.c(1)
    for k, (cx, cy, ang) in enumerate(((10, 18, -70), (16, 16, -90), (22, 18, -110))):
        F = Fr(cx, cy, ang)
        ic.poly([(-9, -2.5), (6, -2.5), (6, 2.5), (-9, 2.5)], c0, fr=F, mat="plastic", sh="cyly")
        ic.poly([(-12, -2.7), (-8, -2.7), (-8, 2.7), (-12, 2.7)], c1, fr=F, mat="metal", sh="cyly")
        ic.poly([(-12.8, -3.2), (-11.5, -3.2), (-11.5, 3.2), (-12.8, 3.2)], c1, fr=F, mat="metal", dt=1)
        ic.fill(ic.m_rect(5, -1.5, 6, 1.5, fr=F), c0, tone=4, seam="none")
        for v in (-1.0,):
            ic.fill(ic.m_line(*F.pt(-6, v), *F.pt(4, v)), c0, tone=1, seam="none", keep=True)



# ------------------------------------------------------------------ clothing
def mirror(left):
    """left half outline (from top-centre down to bottom-centre) -> full symmetric polygon."""
    return list(left) + [(32 - x, y) for (x, y) in reversed(left)]


def _folds(ic, it, m, col, n=2, y0=12, y1=26):
    for k in range(n):
        x = 10 + it.hb(12, k + 1)
        y = y0 + it.hb(max(1, y1 - y0 - 4), k + 4)
        ic.fill(ic.m_line(x, y, x + 2, y + 3) & m, col, tone=3, seam="none")


def _top(ic, it, col, sleeves="short", hem=27, flare=0.0, neck="crew", mat="cloth", scol=None):
    scol = scol or col
    torso = mirror([(16, 5), (12.5, 5), (8.6, 6.5), (8.3, 13), (8.6 - flare, hem), (16, hem)])
    if sleeves == "short":
        sl = [(8.8, 6.6), (3.5, 12.2), (6.2, 15.6), (9.0, 13.2)]
    elif sleeves == "long":
        sl = [(8.8, 6.6), (5.0, 9.0), (3.2, 24.0), (6.9, 24.6), (8.6, 14.0)]
    else:
        sl = None
    tm = ic.poly(torso, col, mat=mat, sh="sph", p=2.2)
    sms = []
    if sl:
        for pts in (sl, [(32 - x, y) for x, y in sl]):
            sms.append(ic.poly(pts, scol, mat=mat, sh="sph", p=1.6, seam="full"))
    # neckline
    if neck == "crew":
        ic.poly([(12.5, 5), (19.5, 5), (18.5, 6.6), (16, 7.4), (13.5, 6.6)], col, tone=4, seam="none")
        ic.fill(ic.m_line(13, 7, 15, 8) | ic.m_line(17, 8, 19, 7), col, tone=1, seam="none")
    elif neck == "v":
        ic.poly([(12.5, 5), (19.5, 5), (16, 10)], col, tone=4, seam="none")
        ic.fill(ic.m_line(13, 5, 16, 10) | ic.m_line(19, 5, 16, 10), col, tone=1, seam="none")
    elif neck == "collar":
        ic.poly([(12.5, 5), (19.5, 5), (16, 9)], col, tone=4, seam="none")
        ic.poly([(12, 4.4), (16, 8.5), (14, 10.5), (11, 6)], col, mat=mat, dt=-1, seam="full")
        ic.poly([(20, 4.4), (16, 8.5), (18, 10.5), (21, 6)], col, mat=mat, dt=-1, seam="full")
    elif neck == "zip":
        ic.poly([(12.5, 4.0), (19.5, 4.0), (19.5, 6.5), (12.5, 6.5)], col, mat=mat, seam="full")
    return tm, sms


@shape("shirt")
def sh_shirt(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    vis = it.data("clothing", "visual", "tshirt")
    if i == "flannel_shirt":
        tm, sms = _top(ic, it, c0, "long", neck="collar")
        allm = tm
        for m in sms:
            allm = allm | m
        plaid = allm & (((ic.PX % 5) == 1) | ((ic.PY % 5) == 2))
        ic.fill(plaid, c1, tone=2, seam="none")
        ic.fill(plaid & ((ic.PX % 5) == 1) & ((ic.PY % 5) == 2), c1, tone=4, seam="none")
        ic.fill(ic.m_rect(16, 9, 17, 27), c0, tone=4, seam="none")
        ic.pxs([(15, 12), (15, 17), (15, 22)], BONE, tone=2)
        return
    if i == "police_shirt":
        tm, sms = _top(ic, it, c0, "short", neck="collar")
        for x0 in (10, 18):
            ic.rect(x0, 11, x0 + 4, 16, c0, mat="cloth", seam="full")
            ic.fill(ic.m_rect(x0, 11, x0 + 4, 12), c0, tone=1, seam="none")
        ic.stamp(10, 9, [".a.", "aba", ".b."], [c0, BRASS])
        ic.fill(ic.m_rect(16, 9, 17, 27), c0, tone=4, seam="none")
        ic.pxs([(15, 13), (15, 18), (15, 23)], BONE, tone=2)
        ic.fill(ic.m_rect(9, 6, 12, 7) | ic.m_rect(20, 6, 23, 7), c0, tone=4, seam="none")
        return
    if i == "scrubs_top":
        tm, sms = _top(ic, it, c0, "short", neck="v")
        ic.rect(18, 13, 22, 17, c0, mat="cloth", seam="full")
        ic.line(19, 12, 19, 14, BONE, tone=2)
        _folds(ic, it, tm, c0)
        return
    long_ = vis == "longsleeve" or i == "longsleeve_shirt"
    tm, sms = _top(ic, it, c0, "long" if long_ else "short", neck="crew")
    if long_:
        for m in sms:
            ic.fill(m & (ic.Y > 22.5), c0, tone=3, seam="none")
    _folds(ic, it, tm, c0, n=2)
    ic.fill(ic.m_rect(9, 26, 23, 27), c0, tone=3, seam="none", keep=True)


@shape("jacket")
def sh_jacket(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "hoodie":
        ic.ell(16, 6.5, 6.5, 3.5, c0, mat="cloth", dt=1)
        tm, sms = _top(ic, it, c0, "long", neck="none")
        ic.poly([(12, 4.5), (20, 4.5), (18, 8), (14, 8)], c0, tone=4, seam="none")
        ic.poly([(10, 18), (22, 18), (23, 24), (9, 24)], c0, mat="cloth", seam="full")
        ic.fill(ic.m_rect(10, 18, 22, 19), c0, tone=1, seam="none")
        ic.pxs([(14, 9), (14, 10), (14, 11), (18, 9), (18, 10), (18, 11)], BONE, tone=3)
        for m in sms:
            ic.fill(m & (ic.Y > 22.5), c0, tone=3, seam="none")
        ic.fill(ic.m_rect(9, 26, 23, 27), c0, tone=3, seam="none", keep=True)
        return
    if i == "wool_sweater":
        tm, sms = _top(ic, it, c0, "long", neck="crew", mat="knit")
        allm = tm
        for m in sms:
            allm = allm | m
        cable = tm & ((ic.PX == 12) | (ic.PX == 19)) & (ic.Y > 8)
        ic.fill(cable & ((ic.PY % 2) == 0), c0, tone=1, seam="none")
        ic.fill(cable & ((ic.PY % 2) == 1), c0, tone=3, seam="none")
        rib = allm & ((ic.Y > 24) | ((ic.Y > 22.5) & ~tm)) & ((ic.PX % 2) == 0)
        ic.fill(rib, c0, tone=3, seam="none")
        return
    if i == "leather_jacket":
        c1 = it.c(1)
        tm, sms = _top(ic, it, c0, "long", neck="none", mat="leather", hem=26)
        ic.poly([(12.5, 5), (19.5, 5), (17, 12), (15, 12)], c0, tone=4, seam="none")
        ic.poly([(12, 4.2), (15, 12), (13, 14), (10, 7)], c1, mat="leather", seam="full")
        ic.poly([(20, 4.2), (17, 12), (19, 14), (22, 7)], c1, mat="leather", seam="full")
        ic.line(17, 12, 14, 26, STEEL, tone=1)
        ic.rect(8.5, 24, 23.5, 27, c0, mat="leather", seam="full")
        ic.rect(9, 24, 11, 27, STEEL, mat="metal", seam="none")
        ic.pxs([(10, 17), (11, 17), (21, 17), (22, 17)], STEEL_L, tone=1)
        return
    if i == "denim_jacket":
        tm, sms = _top(ic, it, c0, "long", neck="collar", mat="cloth", hem=26)
        for x0 in (10, 18):
            ic.rect(x0, 11, x0 + 4, 15, c0, mat="cloth", seam="full")
            ic.fill(ic.m_rect(x0, 11, x0 + 4, 12), c0, tone=1, seam="none")
            ic.px(x0 + 2, 13, BRASS, tone=1)
        ic.fill(ic.m_rect(16, 9, 17, 26), c0, tone=4, seam="none")
        ic.pxs([(15, 17), (15, 21)], BRASS, tone=1)
        ic.fill(ic.m_rect(9, 22, 24, 23), c0, tone=0, seam="none", keep=True)
        ic.rect(8.6, 25, 23.4, 27, c0, mat="cloth", seam="full")
        for m in sms:
            ic.fill(m & (ic.Y > 22.5), c0, tone=3, seam="none")
        return
    # windbreaker / generic jacket: zip front + contrasting yoke
    tm, sms = _top(ic, it, c0, "long", neck="zip", mat="plastic")
    yoke = tm & (ic.Y > 10) & (ic.Y < 14)
    ic.fill(yoke, mix(c0, BONE, 0.35), "plastic", n=ic.n_sph(16, 16, 8, 11, p=2.2), seam="none")
    ic.fill(ic.m_rect(16, 4, 17, 27), DARK, tone=1, seam="none")
    ic.px(16, 9, STEEL_L, tone=0)
    for m in sms:
        ic.fill(m & (ic.Y > 10) & (ic.Y < 14), mix(c0, BONE, 0.35), tone=2, seam="none")
        ic.fill(m & (ic.Y > 22.5), c0, tone=3, seam="none")
    ic.fill(ic.m_rect(9, 26, 23, 27), c0, tone=3, seam="none", keep=True)


@shape("coat")
def sh_coat(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "winter_coat":
        tm, sms = _top(ic, it, c0, "long", hem=29, flare=0.8, neck="none")
        allm = tm
        for m in sms:
            allm = allm | m
        ic.fill(allm & ((ic.PY % 4) == 1) & (ic.Y > 8), c0, tone=4, seam="none")
        ic.fill(allm & ((ic.PY % 4) == 2) & (ic.Y > 8), c0, tone=1, seam="none")
        ic.fill(ic.m_rect(16, 6, 17, 29), DARK, tone=2, seam="none")
        fur = ic.m_ell(16, 5.5, 7.5, 3.2) & ~ic.m_ell(16, 6.2, 4.0, 1.8)
        ic.fill(fur, c1, "knit", n=ic.n_sph(16, 5.5, 7.5, 3.2), seam="full", noise=0.35)
        ic.fill(ic.m_ell(16, 6.2, 4.0, 1.8), c0, tone=4, seam="none")
        return
    if i == "firefighter_jacket":
        tm, sms = _top(ic, it, c0, "long", hem=28, flare=0.5, neck="collar")
        allm = tm
        for m in sms:
            allm = allm | m
        for y0 in (16, 25):
            ic.fill(allm & (ic.Y > y0) & (ic.Y < y0 + 2), c1, tone=1, seam="none")
            ic.fill(allm & (ic.Y > y0 + 1) & (ic.Y < y0 + 2), BONE, tone=1, seam="none")
        ic.fill(ic.m_rect(16, 9, 17, 28), c0, tone=4, seam="none")
        for y in (12, 20):
            ic.rect(14, y, 19, y + 2, DARK, mat="metal", seam="none")
        return
    # raincoat: hooded, glossy, toggles
    ic.ell(16, 6, 6.5, 4.0, c0, mat="plastic", dt=1)
    tm, sms = _top(ic, it, c0, "long", hem=29, flare=1.0, neck="none", mat="plastic")
    ic.poly([(12, 4.5), (20, 4.5), (18.5, 8), (13.5, 8)], c0, tone=4, seam="none")
    ic.fill(ic.m_rect(16, 8, 17, 29), c0, tone=4, seam="none")
    for y in (12, 17, 22):
        ic.rect(14, y, 16, y + 1, DARK, seam="none")
    for x0 in (9.5, 19):
        ic.rect(x0, 20, x0 + 3.5, 22, c0, mat="plastic", seam="full")


@shape("vest")
def sh_vest(ic, it):
    c0, c1 = it.c(0), it.c(1)
    body = mirror([(16, 6), (13, 4), (9.5, 4.5), (9, 10), (7.5, 12), (8, 27), (16, 27)])
    if it.id == "scrap_armor_vest":
        ic.poly(body, c1, mat="leather", sh="sph", p=2)
        ic.poly([(12.5, 4.5), (19.5, 4.5), (16, 9)], c1, tone=4, seam="none")
        plates = [(8.5, 10, 15.5, 17), (16.5, 10, 23.5, 17), (8.5, 17.5, 15.5, 24), (16.5, 17.5, 23.5, 24),
                  (10, 22, 22, 26.5)]
        for k, (a, b, c, d) in enumerate(plates):
            dt = it.hb(2, k)
            ic.rect(a, b, c, d, c0, mat="metal", seam="full", dt=dt)
            ic.pxs([(a + 1, b + 1), (c - 1.5, b + 1)], STEEL_L, tone=0)
        ic.fill(ic.filled & (ic.rid == ic._r(c0)) & (ic.hashn(41) > 0.84), RUST, tone=2, seam="none")
        for y in (13, 20):
            ic.rect(5.5, y, 8.5, y + 2, c1, mat="leather")
            ic.rect(23.5, y, 26.5, y + 2, c1, mat="leather")
        return
    ic.poly(body, c0, mat="cloth", sh="sph", p=2)
    ic.poly([(12.5, 4.5), (19.5, 4.5), (16, 8)], c0, tone=4, seam="none")
    ic.rect(10, 11, 22, 16, c1, mat="cloth", seam="full")
    ic.fill(ic.m_rect(11, 12, 21, 13), BONE, tone=3, seam="none")
    for x0 in (9, 13.5, 18):
        ic.rect(x0, 18, x0 + 4, 24, c1, mat="cloth", seam="full", dt=1)
        ic.fill(ic.m_rect(x0, 18, x0 + 4, 19), c1, tone=1, seam="none")
    ic.fill(ic.m_rect(7, 14, 9, 16) | ic.m_rect(23, 14, 25, 16), c1, tone=3)


@shape("pants")
def sh_pants(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    left = [(8, 6), (16, 6), (16, 13), (15, 29), (7.5, 29), (7, 13)]
    right = [(32 - x, y) for x, y in left]
    mat = "cloth"
    for pts, cx in ((left, 11.5), (right, 20.5)):
        ic.poly(pts, c0, mat=mat, n=ic.n_cylx(cx, 4.6), seam="full")
    ic.rect(7.5, 4, 24.5, 7, c0, mat=mat, sh="cylx", seam="full", dt=1)
    ic.line(16, 7, 16, 12, c0, tone=4)
    ic.fill(ic.m_line(9, 8, 12, 11) | ic.m_line(23, 8, 20, 11), c0, tone=4, seam="none")
    if i == "jeans":
        ic.fill((ic.m_line(17, 8, 17, 12)) | ic.m_rect(8, 28, 16, 29) | ic.m_rect(17, 28, 25, 29),
                c0, tone=0, seam="none", keep=True)
        ic.pxs([(9, 8), (23, 8)], BRASS, tone=1)
        ic.pxs([(10, 4), (16, 4), (22, 4)], c0, tone=4)
    elif i == "cargo_pants":
        for x0 in (6.5, 21.5):
            ic.rect(x0, 15, x0 + 4.5, 21, c0, mat=mat, seam="full")
            ic.fill(ic.m_rect(x0, 15, x0 + 4.5, 16.5), c0, tone=1, seam="none")
    elif i == "sweatpants":
        ic.fill(ic.m_rect(7, 26, 16, 29) | ic.m_rect(17, 26, 26, 29), c0, tone=3, seam="none", keep=True)
        ic.fill((ic.m_rect(7, 26, 26, 29)) & ((ic.PX % 2) == 0), c0, tone=4, seam="none", keep=True)
        ic.pxs([(15, 7), (15, 8), (17, 7), (17, 8)], BONE, tone=2)
    elif i == "police_pants":
        ic.fill(ic.m_line(8, 8, 8, 28) | ic.m_line(24, 8, 24, 28), mix(c0, "#c9c2a8", 0.5), tone=1,
                seam="none", keep=True)
        ic.rect(7.5, 4, 24.5, 6, DARK, mat="leather", seam="full")
        ic.rect(14.5, 4, 17.5, 6, BRASS, mat="metal", seam="none")
    else:
        ic.pxs([(15, 7), (15, 8), (17, 7), (17, 8)], BONE, tone=2)


@shape("shorts")
def sh_shorts(ic, it):
    c0 = it.c(0)
    left = [(7.5, 7), (16, 7), (16, 15), (15, 25), (5.5, 24), (6.5, 14)]
    right = [(32 - x, y) for x, y in left]
    for pts, cx in ((left, 11), (right, 21)):
        ic.poly(pts, c0, mat="cloth", n=ic.n_cylx(cx, 5.2), seam="full")
    ic.rect(7, 5, 25, 8, c0, mat="cloth", sh="cylx", seam="full", dt=1)
    ic.line(16, 8, 16, 13, c0, tone=4)
    ic.fill(ic.m_line(8, 9, 11, 13) | ic.m_line(24, 9, 21, 13), c0, tone=4, seam="none")
    for x0 in (6, 21.5):
        ic.rect(x0, 16, x0 + 4.5, 21, c0, mat="cloth", seam="full")
    ic.fill(ic.m_line(6, 23, 15, 24) | ic.m_line(17, 24, 26, 23), c0, tone=0, seam="none", keep=True)


def _boot(ic, col, sole, tall=12, laces=None, collar=None, dx=0, dy=0, dt=0, toe=None, mat="leather"):
    top = 25 - tall
    up = [(6 + dx, top + dy), (15 + dx, top + dy), (16 + dx, 17 + dy), (24 + dx, 19 + dy), (28 + dx, 22 + dy),
          (28 + dx, 25 + dy), (5 + dx, 25 + dy), (5.5 + dx, top + 4 + dy)]
    m = ic.poly(up, col, mat=mat, sh="sph", p=1.6, dt=dt, seam="full")
    ic.rect(4.5 + dx, 25 + dy, 29 + dx, 28 + dy, sole, mat="rubber", dt=dt)
    ic.fill(ic.m_rect(4.5 + dx, 27 + dy, 29 + dx, 28 + dy) & ((ic.PX % 2) == 0), sole, tone=4, seam="none")
    if toe:
        ic.fill(m & (ic.X > 22 + dx) & (ic.Y > 19 + dy), toe, "leather",
                n=ic.n_sph(26 + dx, 23 + dy, 4, 4), seam="none", dt=dt)
    if collar:
        ic.rect(5.5 + dx, top - 1 + dy, 15.5 + dx, top + 2 + dy, collar, mat="cloth", dt=dt, seam="full")
    if laces:
        for k in range(0, max(1, tall - 5), 2):
            y = top + 3 + k + dy
            ic.fill(ic.m_line(14 + dx + k * 0.4, y, 16 + dx + k * 0.4, y + 1) & m, laces, tone=1 + dt,
                    seam="none")
    return m


@shape("boots")
def sh_boots(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "rubber_boots":
        for dx, dy, dt in ((-2, -3, 1), (1, 0, 0)):
            _boot(ic, c0, DARK, tall=21, dx=dx, dy=dy, dt=dt, mat="rubber")
            ic.fill(ic.m_rect(5 + dx, 4 + dy, 16 + dx, 5 + dy) & ic.filled, c0, tone=0 + dt, seam="none")
        return
    if i == "combat_boots":
        for dx, dy, dt in ((-2, -3, 1), (1, 0, 0)):
            _boot(ic, c0, "#26262a", tall=17, laces="#5a5a56", dx=dx, dy=dy, dt=dt)
        return
    if i == "work_boots":
        for dx, dy, dt in ((-2, -3, 1), (1, 0, 0)):
            _boot(ic, c0, c1, tall=13, laces=WOOD_L, dx=dx, dy=dy, dt=dt, toe=mix(c0, "#2a2420", 0.35))
        return
    for dx, dy, dt in ((-2, -3, 1), (1, 0, 0)):
        _boot(ic, c0, "#3a3430", tall=14, laces="#8c4a42", collar=c1, dx=dx, dy=dy, dt=dt, toe=c1)


@shape("shoes")
def sh_shoes(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "flip_flops":
        for cx, ang, dt in ((10.5, 96, 1), (21.5, 84, 0)):
            F = Fr(cx, 16, ang)
            sole = [(-13, -3.6), (-6, -5.0), (6, -4.2), (12, -3.4), (13.5, 0), (12, 3.4), (6, 4.2),
                    (-6, 4.6), (-13, 3.4), (-14.5, 0)]
            ic.poly(sole, c0, fr=F, mat="rubber", dt=dt)
            ic.fill(ic.m_poly(sole, F) & ~ic.m_poly([(q[0] * 0.8, q[1] * 0.72) for q in sole], F), c0,
                    tone=4, seam="none")
            for side in (-1, 1):
                ic.tube([F.pt(-9, 0), F.pt(-3, side * 2.5), F.pt(2, side * 4.4)], 0.9, c1, mat="plastic",
                        dt=dt, seam="full")
            ic.ell(*F.pt(-9, 0), 1.3, 1.3, c1, mat="plastic", dt=dt)
        return
    for dx, dy, dt in ((-2, -4, 1), (1, 0, 0)):
        up = [(6 + dx, 16 + dy), (12 + dx, 15 + dy), (15 + dx, 18 + dy), (24 + dx, 19 + dy), (28 + dx, 22 + dy),
              (28 + dx, 25 + dy), (5 + dx, 25 + dy)]
        m = ic.poly(up, c0, mat="cloth", sh="sph", p=1.6, dt=dt, seam="full")
        ic.rect(4.5 + dx, 24 + dy, 29.5 + dx, 27 + dy, "#c9c2b0", mat="rubber", dt=dt)
        ic.fill(ic.m_rect(4.5 + dx, 26 + dy, 29.5 + dx, 27 + dy), "#c9c2b0", tone=3 + dt, seam="none")
        ic.poly([(11 + dx, 22 + dy), (20 + dx, 19.5 + dy), (22 + dx, 21 + dy), (12 + dx, 24 + dy)], c1,
                mat="cloth", dt=dt, seam="none")
        for k in range(3):
            ic.fill(ic.m_line(14 + dx + 2 * k, 17 + dy + 0.4 * k, 15 + dx + 2 * k, 18 + dy) & m, BONE,
                    tone=1 + dt, seam="none")


@shape("hat")
def sh_hat(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "beanie":
        ic.ell(16, 18, 11, 13, c0, mat="knit", p=1.4)
        ic.cut(ic.m_rect(0, 25, 32, 40))
        ic.rect(5, 19, 27, 26, c0, r=1.5, mat="knit", sh="cylx", seam="full")
        ic.fill(ic.m_rect(5, 19, 27, 26) & ((ic.PX % 2) == 0), c0, tone=3, seam="none", keep=True)
        ic.fill(ic.m_rect(5, 19, 27, 20), c0, tone=1, seam="none", keep=True)
        return
    if it.id == "sun_hat":
        ic.ell(16, 20, 14, 5, c0, mat="cloth", p=1.2, seam="full")
        ic.ell(16, 15, 8.5, 8, c0, mat="cloth", p=1.3)
        ic.cut(ic.m_rect(0, 21, 40, 40) & ~ic.m_ell(16, 20, 14, 5))
        ic.fill(ic.m_rect(7.5, 16, 24.5, 18) & ic.m_ell(16, 15, 8.5, 8), c1, tone=2, seam="none", keep=True)
        return
    if it.id in ("loose_hood", "balaclava"):
        ic.ell(16, 16, 11, 12.5, c0, mat="knit" if it.id == "balaclava" else "cloth", p=1.3, seam="full")
        if it.id == "balaclava":
            ic.rect(9, 13, 23, 17, "#d8b89a", r=1.5, mat="organic", seam="full")
            ic.pxs([(12, 15), (13, 15), (19, 15), (20, 15)], DARK, tone=1)
        else:
            ic.ell(16, 18, 7.5, 8.5, c1, mat="cloth", sh="flat", tone=4, seam="full")
        return
    # baseball cap, 3/4 side
    ic.ell(14, 19, 10, 10, c0, mat="cloth", p=1.2)
    ic.cut(ic.m_rect(0, 21, 40, 40))
    ic.poly([(18, 18.5), (28, 18), (30, 20), (28, 22.5), (18, 22)], c0, mat="cloth", dt=1, seam="full")
    ic.fill(ic.m_line(14, 9, 14, 20) | ic.m_line(9, 11, 7, 20), c0, tone=3, seam="none", keep=True)
    ic.ell(14, 9, 1.6, 1.0, c0, mat="cloth", dt=-1)
    ic.rect(4, 19, 18, 22, c0, mat="cloth", seam="full", dt=1)
    ic.pxs([(11, 14), (12, 14), (11, 15)], mix(c0, BONE, 0.4), tone=2)


@shape("glasses")
def sh_glasses(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.seg(3, 12, 6.5, 15, 0.8, c0, mat="plastic", seam="full")
    ic.seg(29, 12, 25.5, 15, 0.8, c0, mat="plastic", seam="full")
    for cx in (10.5, 21.5):
        ic.ell(cx, 17, 5.6, 4.6, c0, mat="plastic", seam="full")
        ic.ell(cx, 17, 4.2, 3.3, c1, mat="glass", seam="full")
        ic.pxs([(cx - 2, 15), (cx - 1, 15), (cx - 2, 16)], mix(c1, BONE, 0.7), tone=1)
    ic.rect(15, 15, 17, 17, c0, mat="plastic", seam="full")


@shape("mask_cloth")
def sh_mask_cloth(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.seg(3, 12, 7, 15, 0.7, c1, mat="cloth", seam="full")
    ic.seg(29, 12, 25, 15, 0.7, c1, mat="cloth", seam="full")
    ic.poly([(6, 12), (16, 10), (26, 12), (26, 21), (16, 25), (6, 21)], c0, sh="cylx", mat="cloth", seam="full")
    for y in (15, 18):
        ic.fill(ic.m_line(8, y, 24, y) & ic.filled, c0, tone=3, seam="none", keep=True)


@shape("earring")
def sh_earring(ic, it):
    c0 = it.c(0)
    for cx, cy in ((11, 12), (21, 15)):
        ic.fill(ic.m_ell(cx, cy + 6, 4.2, 4.2) & ~ic.m_ell(cx, cy + 6, 2.6, 2.6), c0, mat="metal",
                n=ic.n_sph(cx, cy + 6, 4.2, 4.2), seam="full")
        ic.ell(cx, cy, 1.4, 1.4, c0, mat="metal", seam="full")


@shape("scarf")
def sh_scarf(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.ell(16, 12, 11, 6, c0, mat="knit", p=1.2, seam="full")
    ic.cut(ic.m_ell(16, 11, 6.5, 2.8))
    ic.poly([(17, 14), (23, 14), (24, 28), (18, 28)], c0, mat="knit", seam="full")
    ic.poly([(12, 15), (17, 15), (15, 26), (10, 25)], c0, mat="knit", dt=1, seam="full")
    for y in (25, 27):
        ic.fill(ic.m_rect(17, y, 25, y + 1) & ic.filled, c1, tone=2, seam="none", keep=True)
    ic.fill(ic.m_rect(9, 23, 16, 24) & ic.filled, c1, tone=2, seam="none", keep=True)


@shape("chain")
def sh_chain(ic, it):
    c0, c1 = it.c(0), it.c(1)
    for k in range(15):
        a = math.radians(k * 180 / 14)
        x = 16 + 11 * math.cos(a)
        y = 6 + 12 * math.sin(a)
        ic.ell(x, y, 1.4, 1.2, c0, mat="metal", seam="full")
    ic.ell(16, 23.5, 2.6, 3.6, c0, mat="metal", seam="full")
    ic.ell(16, 23.5, 1.1, 1.8, c1, mat="metal", seam="none")


@shape("belt")
def sh_belt(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(2, 13), (30, 9), (30, 15), (2, 19)], c0, mat="leather", seam="full")
    ic.rect(12, 9, 20, 19, c1, r=1, mat="metal", seam="full")
    ic.rect(14, 11, 18, 17, c0, mat="leather", seam="none")
    for x in (5, 24, 27):
        ic.px(x, 16 - (x - 2) * 0.21, DARK, tone=1)


@shape("bandana")
def sh_bandana(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(3, 8), (29, 8), (16, 27)], c0, mat="cloth", seam="full")
    ic.fill(ic.m_rect(3, 8, 29, 10) & ic.filled, c0, tone=1, seam="none", keep=True)
    for (x, y) in ((10, 12), (16, 12), (22, 12), (13, 16), (19, 16), (16, 20)):
        ic.ell(x, y, 1.1, 1.1, c1, mat="cloth", seam="none")


@shape("helmet")
def sh_helmet(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "hard_hat":
        ic.ell(16, 19, 10, 12, c0, mat="plastic", p=1.3)
        ic.cut(ic.m_rect(0, 21, 40, 40))
        ic.rect(13.5, 7, 18.5, 21, c0, sh="cylx", mat="plastic", seam="full", dt=-1)
        ic.ell(16, 21, 13.5, 2.6, c0, mat="plastic", seam="full")
        ic.fill(ic.m_ell(16, 21.5, 13.5, 2.6) & ~ic.m_ell(16, 20.5, 13.5, 2.6), c0, tone=4, seam="none")
        return
    if i == "firefighter_helmet":
        ic.ell(15, 18, 10, 11, c0, mat="plastic", p=1.3)
        ic.cut(ic.m_rect(0, 20, 40, 40))
        ic.poly([(3, 18), (27, 18), (29, 21), (17, 22), (3, 26), (1.5, 24)], c0, mat="plastic", seam="full")
        ic.poly([(13, 10), (17, 10), (18, 16), (15, 18), (12, 16)], c1, mat="metal", seam="full")
        ic.pxs([(15, 12), (15, 13)], BRASS, tone=1)
        ic.fill(ic.m_rect(6, 8, 24, 9) & ic.filled, c0, tone=1, seam="none")
        return
    if i == "motorcycle_helmet":
        ic.ell(16, 16, 12, 12, c0, mat="plastic", p=1.3)
        ic.cut(ic.m_rect(0, 27, 40, 40))
        vis = ic.m_poly([(11, 11), (28, 12), (28, 20), (12, 19)])
        ic.fill(vis & ic.filled, c1, "glass", n=ic.n_sph(20, 15, 9, 5), seam="full")
        ic.fill(ic.m_line(14, 12, 24, 12) & vis, c1, tone=0, seam="none")
        ic.rect(4, 24, 28, 27, c0, r=1, mat="plastic", dt=1, seam="full")
        return
    # riot helmet: dome + clear visor + neck guard
    ic.ell(16, 16, 11, 11, c0, mat="plastic", p=1.3)
    ic.cut(ic.m_rect(0, 24, 40, 40))
    ic.poly([(4, 18), (9, 18), (9, 28), (3, 26)], c0, mat="cloth", dt=1, seam="full")
    vis = ic.m_poly([(8, 13), (28, 13), (29, 26), (10, 28)])
    ic.fill(vis, c1, "glass", n=ic.n_sph(19, 20, 10, 8), seam="full")
    ic.fill(ic.m_line(12, 15, 24, 15) & vis, c1, tone=0, seam="none")
    ic.fill(ic.m_line(26, 16, 27, 24) & vis, c1, tone=1, seam="none")
    ic.rect(7, 12, 29, 14, DARK, mat="rubber", seam="full")


@shape("gloves")
def sh_gloves(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    mat = {"wool_gloves": "knit", "leather_gloves": "leather"}.get(i, "cloth")
    for k, (ox, oy, ang, dt) in enumerate(((10, 14, -14, 1), (20, 17, 10, 0))):
        F = Fr(ox, oy, ang)
        fingers = [(-4.5, -11, -2.5), (-2.0, -13, 0.0), (0.5, -12.5, 2.5), (3.0, -10, 4.8)]
        for (a, top, b) in fingers:
            ic.poly([(a, top + 1), (a + 0.5, top), (b - 0.5, top), (b, top + 1), (b, -3), (a, -3)], c0, fr=F,
                    mat=mat, sh="cylx", dt=dt, seam="full")
        ic.poly([(-5, -5), (5, -5), (5.5, 5), (-4.5, 5)], c0, fr=F, mat=mat, sh="sph", p=1.6, dt=dt)
        ic.poly([(-5, -1), (-9.5, -7), (-10.5, -5.5), (-7, 2), (-4.5, 3)], c0, fr=F, mat=mat, sh="sph",
                dt=dt, seam="full")
        ic.poly([(-5, 4.5), (5.8, 4.5), (6, 10.5), (-5, 10.5)], c1 if i == "work_gloves" else c0, fr=F,
                mat=mat, sh="cylx", dt=dt + (0 if i == "work_gloves" else 1), seam="full")
        if mat == "knit":
            cuff = ic.m_poly([(-5, 4.5), (5.8, 4.5), (6, 10.5), (-5, 10.5)], F)
            ic.fill(cuff & ((ic.PX % 2) == 0), c0, tone=4, seam="none")
        if i == "work_gloves":
            tips = ic.m_poly([(-4.5, -13), (4.8, -13), (4.8, -9), (-4.5, -9)], F) & ic.filled & \
                (ic.rid == ic._r(c0))
            ic.fill(tips, c1, tone=2 + dt, seam="none")


@shape("gas_mask")
def sh_gas_mask(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly_line([(4, 12), (8, 9)], DARK, tone=3)
    ic.poly_line([(28, 12), (24, 9)], DARK, tone=3)
    face = mirror([(16, 4), (11, 4.5), (6.5, 8), (5.5, 15), (8, 22), (12, 26), (16, 27)])
    ic.poly(face, c0, mat="rubber", sh="sph", p=1.6)
    for cx in (11, 21):
        ic.ell(cx, 13, 3.8, 3.6, DARK, mat="metal", seam="full")
        ic.ell(cx, 13, 2.7, 2.5, "#7a8a8a", mat="glass")
        ic.px(cx - 1, 12, "#9aaaaa", tone=0)
    ic.ell(16, 23, 4.8, 4.8, c1, mat="metal", p=1.5, seam="full")
    ic.fill(annulus(ic, 16, 23, 3.2, 2.0), c1, tone=4, seam="none")
    ic.fill(ic.m_rect(12, 22, 21, 23) & ic.m_ell(16, 23, 4.8, 4.8) & ((ic.PX % 2) == 0), c1, tone=3,
            seam="none")


# ------------------------------------------------------------------ bags
@shape("backpack")
def sh_backpack(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    ic.fill(annulus(ic, 16, 6, 3.2, 1.6) & (ic.Y < 7), DARK, "rubber", n=ic.n_sph(16, 6, 3.2, 3.2))
    if i == "backpack_hiking":
        ic.rect(6, 14, 9, 27, c1, mat="cloth", dt=1)
        ic.rect(23, 14, 26, 27, c1, mat="cloth", dt=1)
        ic.rect(8, 8, 24, 30, c0, r=3.5, mat="cloth", sh="sph", p=2.2)
        ic.rect(6.5, 4, 25.5, 9, "#7a6e5a", r=2.4, mat="cloth", sh="cyly")
        ic.fill(ic.m_rect(7, 6, 25, 7) & ic.filled & ((ic.PX % 3) == 0), "#7a6e5a", tone=4, seam="none")
        for x in (11, 21):
            ic.rect(x, 3, x + 1.5, 10, c1, seam="none", tone=2)
        ic.rect(10, 19, 22, 28, c0, r=2, mat="cloth", seam="full")
        ic.fill(ic.m_rect(11, 21, 21, 22), c1, tone=2, seam="none")
        for y in (13, 16):
            ic.rect(8, y, 24, y + 1, c1, seam="none", tone=2)
            ic.rect(15, y - 0.5, 17, y + 1.5, STEEL, mat="metal", seam="none")
        return
    if i == "tactical_backpack":
        ic.rect(6, 7, 26, 29, c0, r=3, mat="cloth", sh="sph", p=2.4)
        molle = ic.m_rect(8, 11, 24, 27) & ((ic.PY % 3) == 0)
        ic.fill(molle, c1, tone=2, seam="none")
        ic.fill(molle & ((ic.PX % 4) == 0), c1, tone=4, seam="none")
        ic.rect(10, 13, 22, 19, c0, r=1, mat="cloth", seam="full")
        ic.rect(12, 14, 20, 17, c1, mat="cloth", seam="none", dt=-1)
        ic.rect(9, 21, 23, 28, c0, r=1.5, mat="cloth", seam="full")
        ic.fill(ic.m_rect(9, 21, 23, 22), c0, tone=1, seam="none")
        return
    # school backpack: rounded top, front pocket in accent colour
    ic.rect(6, 7, 26, 29, c0, r=5, mat="cloth", sh="sph", p=2.2)
    ic.fill(ic.m_line(7, 15, 25, 15) & ic.filled, c0, tone=0, seam="none")
    ic.rect(9, 17, 23, 28, c1, r=2.5, mat="cloth", sh="sph", p=2, seam="full")
    ic.fill(ic.m_rect(10, 19, 22, 20), c1, tone=4, seam="none")
    ic.pxs([(21, 19), (21, 20), (22, 21)], STEEL_L, tone=1)
    ic.rect(5, 18, 7, 25, c0, mat="cloth", dt=1, seam="none")


@shape("duffel")
def sh_duffel(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.fill(annulus(ic, 16, 12, 9, 7, ry_out=7, ry_in=5.5) & (ic.Y < 12), c1, "cloth",
            n=ic.n_sph(16, 12, 9, 7))
    ic.rect(3, 12, 29, 27, c0, r=5.5, mat="cloth", sh="cyly")
    for cx in (5.5, 26.5):
        ic.ell(cx, 19.5, 3.0, 7.0, c0, mat="cloth", seam="full", dt=1)
    ic.fill(ic.m_line(7, 13, 25, 13), DARK, tone=2, seam="none")
    ic.pxs([(20, 13), (20, 14)], STEEL_L, tone=0)
    for x in (10, 21):
        ic.rect(x, 12, x + 2, 27, c1, mat="cloth", seam="full")


@shape("satchel")
def sh_satchel(ic, it):
    c0 = it.c(0)
    c1 = it.c(1, tone_hex(c0, 3))
    ic.fill(annulus(ic, 16, 14, 11, 9.5, ry_out=11, ry_in=9.5) & (ic.Y < 14), c1, "leather",
            n=ic.n_sph(16, 14, 11, 11))
    ic.rect(5, 12, 27, 28, c0, r=2.5, mat="leather", sh="sph", p=2.4)
    ic.poly([(5, 12), (27, 12), (27, 20), (16, 22), (5, 20)], c0, mat="leather", seam="full", dt=-1)
    ic.rect(14, 18, 18, 23, BRASS, mat="metal", seam="full")
    ic.px(15, 20, OUT, tone=2)
    ic.fill(ic.m_line(6, 13, 26, 13), c0, tone=0, seam="none", keep=True)



def arc_pts(cx, cy, rx, ry, a0, a1, n=12):
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * k / (n - 1))),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * k / (n - 1)))) for k in range(n)]


def box3(ic, x0, y0, x1, y1, d, col, mat="paper", dt=0, cont=0.9):
    """3/4 box: front face x0..x1/y0..y1, top + right faces of depth d."""
    ic.poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], col, mat=mat, cont=cont, dt=dt)
    ic.poly([(x0, y0), (x0 + d, y0 - d), (x1 + d, y0 - d), (x1, y0)], col, tone=min(4, 1 + dt), seam="none")
    ic.poly([(x1, y0), (x1 + d, y0 - d), (x1 + d, y1 - d), (x1, y1)], col, tone=min(4, 3 + dt), seam="none")
    return ic.m_rect(x0, y0, x1, y1)


# ------------------------------------------------------------------ food
@shape("bag_snack")
def sh_bag_snack(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "instant_noodles":
        m = ic.rect(3, 9, 29, 24, c0, r=2.5, mat="plastic", sh="sph", p=2.5)
        ic.fill(m & ((ic.X < 6) | (ic.X > 26)) & ((ic.PY % 2) == 0), c0, tone=4, seam="none")
        ic.rect(9, 12, 23, 21, c1, r=1.5, mat="paper", seam="full")
        for y in (14, 17):
            ic.poly_line([(10 + k, y + (k % 2)) for k in range(0, 13)], "#c9b37a", tone=1)
        ic.fill(ic.m_rect(6, 10, 26, 11), c0, tone=0, seam="none", keep=True)
        return
    body = [(7, 5), (25, 5), (26.5, 16), (25, 28), (7, 28), (5.5, 16)]
    m = ic.poly(body, c0, mat="plastic", sh="sph", p=2.0)
    for (a, b) in ((5, 7.5), (25.5, 28)):
        ic.fill(m & (ic.Y >= a) & (ic.Y < b) & ((ic.PX % 2) == 0), c0, tone=4, seam="none")
        ic.fill(m & (ic.Y >= a) & (ic.Y < b) & ((ic.PX % 2) == 1), c0, tone=1, seam="none")
    ic.ell(16, 16.5, 7, 6, c1, mat="plastic", seam="full", p=1.5)
    if it.id == "peanuts":
        for (x, y) in ((12.5, 14), (16.5, 17.5)):
            ic.ell(x, y, 2.2, 1.6, WOOD_L, mat="organic", seam="shadow")
            ic.ell(x + 2.4, y + 0.8, 2.0, 1.6, WOOD_L, mat="organic", seam="none")
    else:
        for (x, y, r) in ((13.5, 15, 2.8), (18, 18, 2.6)):
            ic.ell(x, y, r, r * 0.75, "#c9b06a", mat="organic", seam="shadow")
    ic.fill(ic.m_line(9, 9, 11, 24) & m, c0, tone=0, seam="none")


@shape("bread")
def sh_bread(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "flatbread":
        ic.ell(16, 18, 13, 7, c0, mat="organic", p=2.5)
        ic.ell(16, 17, 11, 5, c0, sh="flat", tone=1, seam="none")
        ic.fill(ic.m_ell(16, 17.5, 12, 6) & (ic.hashn(7) > 0.82), c1, tone=3, seam="none")
        ic.ell(10, 24, 6, 2.6, c0, mat="organic", dt=1)
        return
    if i == "bait_dough":
        for (x, y) in ((10, 14), (18, 12), (22, 19), (13, 21), (19, 25), (8, 23)):
            ic.ell(x, y, 3.6, 3.2, c0, mat="organic")
        return
    ic.ell(16, 17, 13, 9, c0, mat="organic", p=1.4)
    ic.cut(ic.m_rect(0, 24, 40, 40))
    ic.rect(3.5, 22, 28.5, 25, c0, r=2, mat="organic", dt=1, seam="none")
    for k in range(3):
        x = 9 + 5 * k
        ic.poly([(x, 16), (x + 3, 10.5), (x + 4.5, 11), (x + 1.5, 17)], c1, mat="organic", seam="full")


@shape("fruit_round")
def sh_fruit_round(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i in ("potato", "baked_potato"):
        pts = [(5, 15), (9, 9), (17, 8), (25, 10), (28, 16), (25, 23), (16, 25), (8, 23)]
        m = ic.poly(pts, c0, mat="organic", sh="sph", p=1.4, noise=0.2)
        if i == "baked_potato":
            ic.fill(ic.m_ell(16, 15, 9, 4.5) & m, c0, tone=4, seam="none")
            ic.ell(16, 15, 8, 3.5, c1, mat="organic", seam="none")
            ic.fill(ic.m_line(12, 15, 20, 15) | ic.m_line(16, 13, 16, 17), c1, tone=0, seam="none")
        else:
            ic.pxs([(11, 13), (20, 12), (22, 19), (13, 20)], c1, tone=3)
        return
    if i == "onion":
        ic.ell(16, 19, 10, 9, c0, mat="organic")
        ic.poly([(13, 11), (19, 11), (17, 5), (16, 3), (15, 5)], c0, mat="organic", sh="cylx", seam="none")
        for x0 in (11, 16, 21):
            pts = [(16 + (x0 - 16) * 0.2, 9), (x0 + (x0 - 16) * 0.3, 19), (16 + (x0 - 16) * 0.3, 27)]
            ic.poly_line(pts, c0, tone=3, keep=True)
        ic.fill(ic.m_line(15, 28, 14, 30) | ic.m_line(17, 28, 18, 30), c1, tone=2)
        ic.px(16, 2, c1, tone=3)
        return
    if i == "orange":
        ic.ell(16, 17, 11, 11, c0, mat="organic", noise=0.22)
        ic.stamp(15, 6, ["a.", "aa"], [c0, c1])
        ic.poly([(17, 7), (21, 4), (24, 5), (20, 8)], c1, mat="organic", seam="full")
        return
    if i == "tomato":
        ic.ell(16, 18, 12, 9.5, c0, mat="plastic")
        ic.fill(ic.m_line(10, 11, 11, 25) | ic.m_line(22, 11, 21, 25), c0, tone=3, seam="none", keep=True)
        ic.stamp(11, 7, ["a...a.a..a", ".aa.aaa.a.", "..aaaaaa..", "...aaaa...", "....bb...."],
                 [c0, c1, c1])
        return
    m = ic.m_ell(12.5, 18, 8, 10) | ic.m_ell(19.5, 18, 8, 10)
    ic.fill(m, c0, "plastic", n=ic.n_sph(16, 18, 11.5, 10))
    ic.fill(ic.m_ell(16, 8.5, 2.0, 1.2), c0, tone=4, seam="none")
    ic.line(16, 8, 17, 3, WOOD_D, tone=2)
    ic.poly([(17, 5), (21, 2), (25, 3), (21, 6)], c1, mat="organic", seam="full")
    ic.pxs([(11, 13), (10, 14)], c0, tone=0)


@shape("vegetable_long")
def sh_vegetable_long(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "banana":
        pts = arc_pts(18, 4, 14, 20, 165, 50, 10)
        ic.tube(pts, [1.0, 2.6, 3.6, 4.0, 4.0, 3.8, 3.4, 2.6, 1.8, 1.0], c0, mat="organic")
        for q in (pts[0], pts[-1]):
            ic.ell(q[0], q[1], 1.6, 1.6, c1, mat="organic")
        ic.fill(ic.m_line(int(pts[2][0]), int(pts[2][1]) - 2, int(pts[7][0]), int(pts[7][1]) - 2) & ic.filled,
                c0, tone=0, seam="none")
        return
    if i == "carrot":
        ic.tube([(10, 11), (17, 18), (25, 27)], [3.6, 2.6, 0.7], c0, mat="organic")
        for k in range(4):
            a = 12 + 3.2 * k
            ic.fill(ic.m_line(a - 1, a + 2, a + 1, a) & ic.filled, c0, tone=3, seam="none")
        for (dx, dy) in ((-6, -2), (-3, -7), (1, -7)):
            ic.tube([(10, 11), (10 + dx * 0.5, 11 + dy * 0.5), (10 + dx, 11 + dy)], [1.4, 1.6, 0.8], c1,
                    mat="organic", seam="full")
        return
    F = D45(16, 16)
    cob = ic.m_ell(2, 0, 13, 4.6, F)
    ic.fill(cob, c0, "organic", n=ic.n_sph(2, 0, 13, 4.6, F))
    ic.fill(cob & ((ic.PX + ic.PY) % 2 == 0) & ((ic.PX - ic.PY) % 4 == 0), c0, tone=4, seam="none")
    ic.fill(cob & ((ic.PX + ic.PY) % 2 == 1) & ((ic.PX - ic.PY) % 4 == 1), c0, tone=1, seam="none")
    for v in (-1, 1):
        ic.poly([(-14, 0), (-6, v * 6.5), (6, v * 5.0), (-4, v * 2.0)], c1, fr=F, mat="organic", seam="full")
    dseg(ic, F, -17, -12, 1.3, c1, mat="organic", dt=1)


@shape("leafy")
def sh_leafy(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "wild_herbs":
        for k, ang in enumerate((-60, -75, -90, -105, -120)):
            G = Fr(16, 27, ang)
            dseg(ic, G, 0, 20, 0.6, c0, mat="organic", dt=1)
            for u, v in ((9, 1), (13, -1), (17, 1), (21, 0)):
                cx, cy = G.pt(u, v * 2.2)
                ic.ell(cx, cy, 2.2, 1.8, c0 if (k + u) % 3 else c1, mat="organic", seam="full")
        ic.rect(13, 22, 19, 25, ROPE, mat="cloth", seam="full")
        return
    ic.ell(16, 17, 12, 11, c0, mat="organic")
    for k, (cx, cy, r) in enumerate(((13, 16, 8.5), (18, 18, 6.5), (15, 19, 4.5))):
        ring = ic.m_ell(cx, cy, r, r * 0.9) & ~ic.m_ell(cx + 0.8, cy + 0.8, r - 1.0, r * 0.9 - 1.0)
        ic.fill(ring & ic.filled, c0, tone=1 + 2 * (k % 2), seam="none")
    ic.fill(ic.m_line(16, 27, 10, 10) | ic.m_line(16, 27, 23, 11), c1, tone=2, seam="none", keep=True)


@shape("meat")
def sh_meat(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "sausage":
        pts = arc_pts(16, 30, 12, 16, 200, 340, 9)
        ic.tube(pts, 3.3, c0, mat="plastic")
        for q in (pts[0], pts[4], pts[-1]):
            ic.ell(q[0], q[1], 1.2, 1.2, c1, mat="organic", seam="full")
        return
    if i in ("raw_chicken", "cooked_chicken"):
        ic.seg(17, 17, 25, 25, 1.6, BONE, mat="matte")
        ic.ell(26, 25.5, 2.4, 2.0, BONE, mat="matte")
        ic.ell(23.5, 27, 2.2, 2.0, BONE, mat="matte")
        F = Fr(13, 13, 45)
        ic.ell(0, 0, 11, 8, c0, fr=F, mat="organic", noise=0.2 if i == "cooked_chicken" else 0.1)
        ic.fill(ic.m_ell(-2, -2, 6, 3.5, F), c1, tone=1, seam="none")
        return
    if i == "charque":
        F = Fr(16, 16, -20)
        for k, v in enumerate((-5, 0, 5)):
            ic.poly([(-13, v - 2.2), (12, v - 2.6), (13, v + 2), (-12, v + 2.4)], c0, fr=F, mat="organic",
                    dt=k % 2)
        ic.fill(ic.filled & (ic.hashn(5) > 0.9), c1, tone=1, seam="none")
        _wraps(ic, F, -2, -1, ROPE, step=1, r=9, tone=1)
        return
    pts = [(5, 14), (9, 8), (17, 6), (25, 8), (28, 15), (26, 22), (18, 26), (9, 25), (5, 21)]
    m = ic.poly(pts, c0, mat="organic", sh="sph", p=1.5)
    if i == "raw_meat":
        ic.fill(m & ~(nb(m, -2, -2) & nb(m, 2, 2)) & (ic.Y < 17), c1, tone=1, seam="none")
        for a, b in (((10, 13), (17, 16)), ((15, 20), (22, 17)), ((18, 11), (23, 13))):
            ic.line(a[0], a[1], b[0], b[1], c1, tone=2, keep=True)
        ic.ell(21, 16, 2.2, 2.0, BONE, mat="matte", seam="full")
    else:
        for k in range(4):
            ic.fill(ic.m_line(8 + 5 * k, 22, 13 + 5 * k, 9) & m, c0, tone=4, seam="none")
        ic.fill(m & (ic.hashn(3) > 0.85), c1, tone=1, seam="none")


@shape("fish")
def sh_fish(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "fish_bait":
        for (x, y, a) in ((10, 11, 20), (21, 12, -15), (15, 22, 5)):
            F = Fr(x, y, a)
            ic.poly([(-6, -4), (5, -4.5), (5, 4.5), (-6, 4)], c0, fr=F, mat="metal", sh="cyly")
            ic.fill(ic.m_ell(5, 0, 2.2, 4.5, F), c1, "organic", n=ic.n_sph(5, 0, 2.2, 4.5, F), seam="full")
            ic.fill(ic.m_rect(-5, -3.5, 4, -2.5, fr=F), c0, tone=0, seam="none", keep=True)
        return

    def fish(cx, cy, L, H, dt=0):
        body = ic.m_ell(cx, cy, L, H)
        tail = ic.m_poly([(cx - L + 2, cy), (cx - L - 4, cy - H), (cx - L - 3, cy), (cx - L - 4, cy + H)])
        ic.fill(tail, c0, "organic", dt=dt + 1)
        ic.fill(body, c0, "organic", n=ic.n_sph(cx, cy, L, H), dt=dt)
        ic.fill(body & (ic.Y > cy + 0.5), c1, "organic", n=ic.n_sph(cx, cy, L, H), seam="none", dt=dt)
        ic.fill(body & ((ic.PX + ic.PY) % 3 == 0) & (ic.Y < cy), c0, tone=min(4, 3 + dt), seam="none")
        ic.poly([(cx - 3, cy - H + 0.5), (cx + 2, cy - H - 2.5), (cx + 4, cy - H + 0.5)], c0, dt=dt + 1,
                seam="none")
        ic.fill(ic.m_line(cx + L - 6, cy - H + 1, cx + L - 7, cy + H - 2) & body, c0, tone=4, seam="none")
        ic.px(cx + L - 3, cy - 1, OUT, tone=2)
        ic.px(cx + L - 4, cy - 2, BONE, tone=1)
        return body
    if i == "small_fish":
        fish(18, 11, 9, 3.6, dt=1)
        fish(14, 21, 10, 4.0)
        return
    b = fish(17, 16, 11, 5.5)
    if i == "cooked_fish":
        for k in range(3):
            ic.fill(ic.m_line(12 + 4 * k, 20, 15 + 4 * k, 12) & b, c0, tone=4, seam="none")


@shape("jar", "glass_jar_water")
def sh_jar(ic, it):
    c0, c1 = it.c(0), it.c(1)
    glass = "#9aa6a4"
    m = ic.rect(7, 9, 25, 29, glass, r=3, mat="glass", sh="cylx")
    if it.shape == "glass_jar_water":
        ic.rect(6.5, 5, 25.5, 9, c1, r=1, mat="metal", sh="cylx")
        ic.fill(ic.m_line(9, 12, 9, 25) & m, glass, tone=0, seam="none")
        ic.fill(ic.m_rect(8, 27, 24, 29) & m, glass, tone=3, seam="none")
        return
    ic.fill(m & (ic.Y > 12), c0, "glass", n=ic.n_cylx(16, 9), seam="none")
    ic.fill(ic.m_line(9, 13, 9, 26) & m, c0, tone=0, seam="none")
    if it.id == "jar_preserves":
        c2 = it.c(2, STEEL)
        ic.rect(6.5, 6, 25.5, 9.5, c2, r=1, mat="metal", sh="cylx")
        ic.poly([(5, 7), (16, 3), (27, 7), (27, 11), (24, 13), (20, 11), (16, 13), (12, 11), (8, 13), (5, 11)],
                c1, mat="cloth", seam="full")
        ic.fill(ic.m_rect(6, 10, 26, 11) & ic.filled, ROPE, tone=1, seam="none")
        ic.rect(10, 17, 22, 23, PAPER, mat="paper", seam="full")
        ic.fill(ic.m_rect(12, 19, 20, 20), DARK, tone=1, seam="none")
    else:
        ic.rect(6.5, 5, 25.5, 9.5, "#8a7a4a", r=1, mat="metal", sh="cylx")
        ic.rect(10, 16, 22, 23, c1, mat="paper", seam="full")
        ic.stamp(13, 17, ["0.0.0", ".0.0.", "0.0.0", ".0.0."], [c0])


@shape("egg")
def sh_egg(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "fried_egg":
        pts = [(4, 16), (7, 9), (14, 6), (22, 7), (28, 12), (27, 20), (22, 25), (13, 26), (6, 23)]
        m = ic.poly(pts, c0, mat="paper", sh="sph", p=3)
        ic.fill(m & ~nb(m, 1, 1), mix(c0, "#a8885a", 0.5), tone=2, seam="none")
        ic.ell(15, 15, 5, 4.5, c1, mat="plastic", seam="full")
        return
    for (cx, cy, dt) in ((12, 15, 1), (20, 18, 0)):
        m = ic.m_ell(cx, cy + 1, 6.5, 8) | ic.m_ell(cx, cy - 2, 5.4, 7)
        ic.fill(m, c0, "matte", n=ic.n_sph(cx, cy, 6.5, 9), dt=dt)
        ic.fill(m & (ic.hashn(cx) > 0.9), c1, tone=3, seam="none")


@shape("cheese")
def sh_cheese(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(3, 15), (28, 11), (28, 23), (3, 26)], c0, mat="matte", cont=0.8)
    ic.poly([(3, 15), (21, 6), (28, 11)], c0, tone=1, seam="none")
    ic.fill(ic.m_rect(27, 11, 29, 23), c1, tone=3, seam="none")
    for (x, y, r) in ((9, 20, 2.0), (17, 17, 1.6), (22, 21, 2.2), (14, 23, 1.2), (17, 10, 1.2)):
        ic.fill(ic.m_ell(x, y, r, r * 0.9), c0, tone=4, seam="none", keep=True)
        ic.fill(ic.m_ell(x + 0.6, y + 0.6, r * 0.6, r * 0.5), c0, tone=3, seam="none", keep=True)


@shape("chocolate_bar")
def sh_chocolate_bar(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "cereal_bar":
        m = ic.rect(3, 11, 29, 22, c0, r=1.5, mat="plastic", sh="cyly")
        ic.fill(m & ((ic.X < 6) | (ic.X > 26)) & ((ic.PY % 2) == 0), c0, tone=4, seam="none")
        ic.rect(9, 11, 15, 22, c1, mat="plastic", sh="cyly", seam="none")
        ic.rect(17, 13, 24, 20, "#8a6a44", mat="organic", seam="full", noise=0.35)
        return
    ic.rect(4, 7, 28, 25, c0, mat="matte")
    for x in range(4, 28, 6):
        for y in range(7, 25, 6):
            ic.rect(x + 0.5, y + 0.5, x + 5.5, y + 5.5, c0, mat="matte", seam="full")
    wrap = ic.m_poly([(3, 15), (29, 9), (29, 26), (3, 26)])
    ic.fill(wrap, c1, "paper", seam="full")
    foil = wrap & ~nb(wrap, 0, -2)
    ic.fill(foil & ((ic.PX % 3) != 0), STEEL_L, tone=1, seam="none")
    ic.fill(ic.m_rect(6, 20, 26, 22) & wrap, c1, tone=0, seam="none")


@shape("bowl")
def sh_bowl(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    body = ic.m_ell(16, 15, 13.5, 12) & (ic.Y > 15)
    ic.fill(body, c1, "matte", n=ic.n_sph(16, 15, 13.5, 12))
    ic.rect(11, 25.5, 21, 28, c1, mat="matte", dt=1)
    ic.fill(ic.m_ell(16, 15, 13.5, 4.5), c1, tone=1, seam="none")
    food = ic.m_ell(16, 15.3, 11.5, 3.3)
    ic.fill(food, c0, "organic", n=ic.n_sph(16, 14, 11.5, 4))
    if i in ("cooked_rice", "rice_and_beans"):
        half = food if i == "cooked_rice" else food & (ic.X < 16)
        rice = "#d9d6cc" if i != "cooked_rice" else c0
        ic.fill(half, rice, tone=1, seam="none")
        ic.fill(half & ((ic.PX + 2 * ic.PY) % 3 == 0), rice, tone=3, seam="none")
        if i == "rice_and_beans":
            ic.fill(food & (ic.X >= 16) & ((ic.PX + ic.PY) % 2 == 0), c0, tone=4, seam="none")
    elif i == "cooked_beans":
        ic.fill(food & ((ic.PX + ic.PY) % 2 == 0), c0, tone=1, seam="none")
        ic.fill(food & ((ic.PX * 3 + ic.PY) % 5 == 0), c0, tone=0, seam="none")
    elif i == "cooked_pasta":
        for y in (13, 15, 17):
            ic.fill(ic.m_line(7, y, 25, y + (1 if y == 15 else -1)) & food, c0, tone=0, seam="none")
        ic.fill(food & (ic.hashn(2) > 0.85), "#8c3a2a", tone=2, seam="none")
    else:
        bits = {"cooked_soup": ("#b07a3e", "#6b7a4a"), "stew": ("#6b3a2a", "#b07a3e"),
                "fish_stew": ("#c9b896", "#6b7a4a")}.get(i, ("#b07a3e", "#6b7a4a"))
        hm = ic.hashn(1)
        ic.fill(food & (hm > 0.78), bits[0], tone=1, seam="none")
        ic.fill(food & (hm < 0.12), bits[1], tone=2, seam="none")
        ic.fill(ic.m_ell(12, 14, 3, 0.9) & food, c0, tone=0, seam="none")
    if it.hb(2):
        ic.seg(20, 13, 27, 4, 0.8, STEEL, mat="metal")
        ic.ell(27.5, 3.5, 1.6, 1.4, STEEL, mat="metal")
    ic.fill(ic.m_ell(16, 15, 13.5, 4.5) & ~ic.m_ell(16, 15, 12.5, 3.6), c1, tone=0, seam="none")


@shape("box")
def sh_box(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "soap":
        ic.rect(4, 11, 26, 25, c0, r=4, mat="matte", sh="sph", p=3)
        ic.rect(6, 9, 28, 22, c0, r=4, mat="matte", sh="sph", p=3, seam="full")
        ic.fill(annulus(ic, 17, 15.5, 6.5, 5.3, ry_out=3.8, ry_in=2.8), c0, tone=3, seam="none")
        ic.fill(ic.m_rect(4, 18, 28, 26) & ic.filled & (ic.X < 12), c1, tone=2, seam="none")
        return
    if i == "guava_paste":
        box3(ic, 4, 12, 24, 26, 4, c0, mat="organic")
        ic.fill(ic.m_rect(4, 16, 24, 22), c1, tone=2, seam="none")
        ic.fill(ic.m_rect(4, 16, 24, 22) & ((ic.PX % 4) == 0), c1, tone=3, seam="none")
        ic.ell(14, 19, 3.2, 2.4, c0, mat="plastic", seam="full")
        return
    if i == "pasta":
        box3(ic, 6, 7, 22, 29, 4, c1)
        ic.rect(9, 12, 19, 21, c0, mat="paper", seam="full")
        for (x, y) in ((10, 13), (14, 14), (11, 17), (15, 18)):
            ic.seg(x, y + 2, x + 3, y, 0.9, c0, mat="organic", seam="full")
        ic.fill(ic.m_rect(8, 24, 20, 25), PAPER, tone=1, seam="none")
        return
    box3(ic, 4, 9, 24, 28, 4, c0)
    ic.fill(ic.m_rect(4, 12, 24, 15), c1, tone=2, seam="none")
    ic.rect(8, 17, 16, 25, "#c9b37a", mat="matte", seam="full")
    ic.stamp(9, 18, [".1.1.1", "......", "1.1.1.", "......", ".1.1.1", "......"], ["#c9b37a"])
    ic.rect(15, 19, 22, 26, "#c9b37a", mat="matte", seam="full", dt=1)


@shape("carton")
def sh_carton(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "juice_box":
        box3(ic, 7, 9, 21, 29, 5, c0)
        ic.ell(13, 19, 4.5, 5, c1, mat="organic", seam="full")
        ic.ell(15, 17, 2, 2, "#b8a35a", mat="organic", seam="none")
        ic.seg(18, 7, 21, 2, 0.8, BONE, mat="plastic")
        ic.seg(21, 2, 24, 3, 0.8, BONE, mat="plastic")
        return
    if i == "coconut_water":
        box3(ic, 7, 9, 21, 29, 5, c0)
        ic.rect(9, 13, 19, 24, c1, mat="paper", seam="full")
        ic.ell(14, 19, 3.5, 3.5, "#6b4a32", mat="organic", seam="full")
        ic.ell(14, 18.5, 2, 1.6, BONE, sh="flat", tone=1, seam="none")
        ic.rect(9.5, 3, 15.5, 7.5, BONE, mat="plastic", sh="cylx")
        return
    ic.poly([(7, 11), (21, 11), (21, 29), (7, 29)], c0, mat="paper", cont=0.9)
    ic.poly([(21, 11), (26, 8), (26, 26), (21, 29)], c0, tone=3, seam="none")
    ic.poly([(7, 11), (14, 5), (21, 11)], c0, tone=1, seam="none")
    ic.poly([(14, 5), (19, 2), (26, 8), (21, 11)], c0, tone=2, seam="none")
    ic.poly([(13, 4), (19, 1), (20, 2.5), (14, 5.5)], c0, tone=0, seam="full")
    ic.fill(ic.m_rect(7, 15, 21, 21), c1, tone=2, seam="none")
    ic.fill(ic.m_poly([(21, 15), (26, 12), (26, 18), (21, 21)]), c1, tone=3, seam="none")
    picto(ic, "drop", 11, 22, c1)


@shape("sack")
def sh_sack(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "plastic_bag":
        for x in (9, 18):
            ic.fill(annulus(ic, x + 2.5, 8, 3.8, 2.2) & (ic.Y < 9), c0, "plastic", n=ic.n_sph(x + 2.5, 8, 4, 4))
        m = ic.poly([(8, 8), (24, 8), (27, 18), (25, 28), (7, 28), (5, 18)], c0, mat="plastic", sh="sph", p=1.6)
        for a in ((11, 12, 13, 25), (19, 11, 21, 24), (15, 16, 18, 20)):
            ic.fill(ic.m_line(*a) & m, c0, tone=3, seam="none")
        ic.fill(ic.m_line(9, 14, 10, 22) & m, c0, tone=0, seam="none")
        return
    body = [(10, 9), (22, 9), (26, 15), (27, 27), (22, 29), (10, 29), (5, 27), (6, 15)]
    if i == "dried_beans":
        m = ic.poly(body, c1, mat="plastic", sh="sph", p=1.8)
        ic.fill(m & (ic.Y > 12) & ((ic.PX + 2 * ic.PY) % 3 != 0), c0, tone=2, seam="none")
        ic.fill(m & (ic.Y > 12) & ((ic.PX + 2 * ic.PY) % 3 == 1) & ((ic.PX % 2) == 0), c0, tone=0,
                seam="none")
    else:
        m = ic.poly(body, c0, mat="cloth", sh="sph", p=1.8, noise=0.25 if i == "burlap_sack" else None)
        if i == "burlap_sack":
            ic.fill(m & ((ic.PX % 2) == 0) & ((ic.PY % 2) == 0), c0, tone=3, seam="none")
        else:
            band = m & (ic.Y > 16) & (ic.Y < 24)
            ic.fill(band, c1, "cloth", n=ic.n_sph(16, 19, 11, 10, p=1.8), seam="none")
            pic = {"rice": "grain", "flour": "wheat", "cassava_flour": "grain", "sugar": "cube",
                   "charcoal": "fire"}.get(i)
            if pic:
                rows = PICTO[pic]
                h, w = len(rows), max(len(r) for r in rows)
                ic.stamp(int(16 - w / 2), int(20 - h / 2), rows, [c0, c0, c0], keep=True)
    ic.poly([(11, 3), (21, 3), (19.5, 9.5), (12.5, 9.5)], c0 if i != "dried_beans" else c1, mat="cloth",
            sh="cylx", seam="full")
    if i == "charcoal":
        for (x, y) in ((13, 4), (17, 3.5), (15, 2)):
            ic.ell(x, y, 2.2, 1.8, "#2e2e2c", mat="stone")
    ic.rect(11.5, 8, 20.5, 10, c1 if i == "burlap_sack" else ROPE, mat="cloth", seam="full")
    ic.fill(ic.m_line(14, 10, 12, 14) & ic.filled, ROPE, tone=3, seam="none")


@shape("salt_shaker")
def sh_salt_shaker(ic, it):
    c0, c1 = it.c(0), it.c(1)
    m = ic.rect(9, 11, 23, 29, "#9aa6a4", r=2.5, mat="glass", sh="cylx")
    ic.fill(m & (ic.Y > 14), c0, "glass", n=ic.n_cylx(16, 7), seam="none", cont=0.8)
    ic.fill(m & ((ic.PX + ic.PY) % 4 == 0) & (ic.Y > 14), c0, tone=3, seam="none")
    ic.fill(ic.m_line(11, 15, 11, 26) & m, c0, tone=0, seam="none")
    ic.ell(16, 8, 7.5, 4.5, c1, mat="metal", p=1.5)
    ic.rect(8.5, 9, 23.5, 12, c1, mat="metal", sh="cylx", seam="full")
    ic.pxs([(14, 6), (17, 6), (15, 7)], OUT, tone=2)


@shape("coffee_tin")
def sh_coffee_tin(ic, it):
    c0, c1 = it.c(0), it.c(1)
    _can(ic, 5, 27, 8, 25, 3.0, c1, c0, (10, 22), mat="plastic", lid="#4a3a30")
    ic.ell(16, 7, 11, 3.0, "#4a3a30", mat="plastic", seam="shadow")
    ic.ell(16, 6.5, 2.5, 1.0, "#4a3a30", sh="flat", tone=1, seam="none")
    for (x, y) in ((12, 14), (17, 16), (14, 18.5), (19, 13)):
        ic.ell(x, y, 1.8, 1.3, "#3a2a20", mat="organic", seam="none")
        ic.px(x, y, "#3a2a20", tone=4)


@shape("berries")
def sh_berries(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "strawberry":
        pts = [(6, 11), (11, 8), (16, 9), (21, 8), (26, 11), (25, 18), (20, 25), (16, 29), (12, 25), (7, 18)]
        m = ic.poly(pts, c0, mat="plastic", sh="sph", p=1.3)
        ic.fill(m & ((ic.PX + 2 * ic.PY) % 4 == 0) & ((ic.PY % 2) == 0) & (ic.Y > 11), "#c9b896", tone=1,
                seam="none")
        ic.stamp(9, 5, ["a.....a..a..", ".aa.a.aa.a..", "..aaaaaaaa..", ".aaaaaaaaaa.", "a...aaaa...a"],
                 [c0, c1, c1])
        ic.line(16, 2, 16, 5, c1, tone=3)
        return
    ic.poly_line([(16, 3), (14, 8), (10, 12)], WOOD_D, tone=2)
    ic.poly_line([(14, 8), (19, 11)], WOOD_D, tone=2)
    for (x, y) in ((11, 14), (17, 13), (22, 16), (8, 19), (14, 19), (20, 21), (11, 24), (17, 25), (24, 22)):
        ic.ell(x, y, 3.2, 3.2, c0, mat="plastic", seam="full")
    ic.poly([(16, 4), (22, 2), (27, 4), (22, 7)], c1, mat="organic", seam="full")


@shape("mushroom")
def sh_mushroom(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "mushroom_poison":
        ic.rect(14, 12, 18, 26, CREAM, mat="matte", sh="cylx")
        ic.ell(16, 27, 4.5, 2.5, CREAM, mat="matte", seam="none")
        ic.ell(16, 18, 4.5, 1.8, CREAM, mat="matte", seam="full", dt=-1)
        cap = ic.m_ell(16, 12, 11, 8) & (ic.Y < 13)
        ic.fill(cap, c0, "matte", n=ic.n_sph(16, 12, 11, 8, p=1.5))
        ic.fill(cap & (ic.hashn(4) > 0.8) & (ic.Y < 12), c1, tone=2, seam="none")
        return
    ic.rect(12.5, 13, 19.5, 27, c1, r=2, mat="matte", sh="cylx")
    cap = ic.m_ell(16, 14, 13, 10) & (ic.Y < 15)
    ic.fill(cap, c0, "organic", n=ic.n_sph(16, 14, 13, 10, p=1.3))
    ic.fill(cap & (ic.Y > 14), c0, tone=4, seam="none")
    ic.fill(ic.m_ell(12, 9, 3, 1.5), c0, tone=0, seam="none", keep=True)


@shape("worm")
def sh_worm(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.ell(16, 26, 12, 3.5, SOIL, mat="stone")
    pts = [(4 + k * 2.4, 15 + 4.5 * math.sin(k * 1.25)) for k in range(11)]
    m = ic.tube(pts, [1.4] + [2.1] * 9 + [1.6], c0, mat="organic")
    ic.fill(m & ((ic.PX + ic.PY) % 3 == 0), c0, tone=3, seam="none")
    ic.fill(m & (ic.X > 14) & (ic.X < 18), c1, tone=1, seam="none")


@shape("cigarettes")
def sh_cigarettes(ic, it):
    c0, c1 = it.c(0), it.c(1)
    box3(ic, 7, 10, 22, 29, 4, c0)
    ic.fill(ic.m_rect(7, 10, 22, 15), c1, tone=2, seam="none")
    ic.fill(ic.m_rect(7, 15, 22, 16), c1, tone=4, seam="none")
    for k, x in enumerate((9, 13, 17)):
        ic.rect(x, 3 + k % 2, x + 3, 11, "#b07a3e" if k != 1 else BONE, mat="paper", sh="cylx")
    ic.poly([(7, 10), (11, 6), (26, 6), (22, 10)], c1, tone=1, seam="full")
    ic.fill(ic.m_rect(10, 21, 19, 22), c0, tone=3, seam="none")



# ------------------------------------------------------------------ medical
@shape("pill_bottle")
def sh_pill_bottle(ic, it):
    c0, c1 = it.c(0), it.c(1)
    m = ic.rect(8, 10, 22, 29, c0, r=2, mat="plastic", sh="cylx")
    ic.rect(7, 5, 23, 11, c1, r=1, mat="plastic", sh="cylx")
    ic.fill(ic.m_rect(7, 5, 23, 11) & ((ic.PX % 2) == 0), c1, tone=3, seam="none", keep=True)
    lab = ic.m_rect(8, 15, 22, 25) & m
    ic.fill(lab, PAPER, "paper", n=ic.n_cylx(15, 7), seam="none")
    ic.fill(ic.m_rect(8, 15, 22, 17) & m, c1, tone=2, seam="none")
    ic.stamp(13, 19, [".a.", "aaa", ".a."], [PAPER, c1])
    ic.fill(ic.m_rect(10, 23, 20, 24), DARK, tone=1, seam="none")
    pill = c1 if mix(c0, "#000000", 0) != c1 else BONE
    for k in range(1 + it.hb(2)):
        ic.ell(25 - 3 * k, 27 - k, 2.2, 1.5, PAPER if c0.lower() < "#c0" else c0, mat="plastic")


@shape("blister")
def sh_blister(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.rect(3, 6, 29, 26, c0, r=1.5, mat="paper")
    ic.fill(ic.m_rect(3, 6, 29, 26) & ~nb(ic.m_rect(3, 6, 29, 26), -1, -1), c0, tone=1, seam="none")
    cols, rows = (4, 2) if it.hb(2) else (3, 2)
    capsule = it.id in ("antidepressants", "cold_meds")
    empty = it.hb(cols * rows, 3)
    xs = [5 + (24 / cols) * (k + 0.5) - 2 for k in range(cols)]
    for r in range(rows):
        for k, x in enumerate(xs):
            cy = 11 + r * 9
            idx = r * cols + k
            if capsule:
                bub = ic.m_rect(x - 1.5, cy - 3.5, x + 4.5, cy + 3.5, r=2.5)
            else:
                bub = ic.m_ell(x + 1.5, cy, 3.2, 3.0)
            if idx == empty:
                ic.fill(bub, c0, tone=4, seam="none")
                ic.fill(bub & (ic.Y < cy - 1), STEEL_L, tone=1, seam="none")
                continue
            ic.fill(bub, "#b8bcbc", "glass", n=ic.n_sph(x + 1.5, cy, 3.2, 3.2), seam="full")
            if capsule:
                ic.fill(ic.m_rect(x - 0.5, cy - 2.5, x + 3.5, cy, r=1.5), c1, tone=1, seam="none")
                ic.fill(ic.m_rect(x - 0.5, cy, x + 3.5, cy + 2.5, r=1.5), c0, tone=2, seam="none")
            else:
                ic.ell(x + 1.5, cy + 0.3, 2.2, 2.0, c1, mat="plastic", seam="none")
    ic.fill(ic.m_rect(5, 24, 27, 25), c0, tone=3, seam="none")


@shape("bandage_roll")
def sh_bandage_roll(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "gauze_pads":
        for k, (x, y) in enumerate(((6, 13), (9, 10), (12, 7))):
            ic.rect(x, y, x + 15, y + 15, c0, r=1, mat="cloth", cont=0.6, dt=(2 - k) // 2)
            ic.fill(ic.m_line(x + 1, y + 7, x + 13, y + 7) & ic.filled, c1, tone=2, seam="none")
        ic.fill(ic.m_rect(12, 7, 27, 22) & ((ic.PX + ic.PY) % 3 == 0), c0, tone=3, seam="none", keep=True)
        return
    if i == "adhesive_bandage":
        # two strips, one over the other: tan tape with a white pad
        for (x0, y0, x1, y1) in ((3, 6, 25, 14), (7, 17, 29, 25)):
            ic.rect(x0, y0, x1, y1, c0, r=3, mat="paper")
            ic.fill(ic.m_rect(x0 + 2, y0 + 2, x1 - 2, y1 - 2) & ((ic.PX + ic.PY) % 3 == 0), c0, tone=3,
                    seam="none", keep=True)
            mx = (x0 + x1) // 2
            ic.rect(mx - 4, y0 + 1, mx + 4, y1 - 1, c1, r=1, mat="cloth", seam="none")
        return
    if i == "sterile_bandage":
        ic.rect(4, 8, 28, 26, c0, r=1, mat="paper")
        ic.fill(ic.m_rect(4, 8, 28, 26) & ((ic.X < 6) | (ic.X > 26)) & ((ic.PY % 2) == 0), c0, tone=3,
                seam="none")
        ic.rect(4, 13, 28, 21, c1, mat="paper", seam="none")
        ic.stamp(13, 14, ["..00..", "000000", "000000", "..00.."], [c0])
        ic.poly([(23, 8), (28, 8), (28, 12)], c0, tone=0, seam="full")
        return
    # rolled gauze seen end-on (3/4): side band to the right, spiral face, loose tail
    ic.poly([(19, 25), (24, 23), (29, 27), (27, 30), (21, 29)], c0, mat="cloth", cont=0.7)
    ic.rect(12, 6, 22, 24, c0, mat="cloth", sh="cyly", cont=0.8)
    ic.ell(22, 15, 4, 9, c0, mat="cloth", cont=0.8, dt=1)
    ic.ell(12, 15, 9, 9, c0, mat="cloth", cont=0.8, seam="full")
    for r, t in ((7.0, 3), (5.0, 1), (3.2, 3)):
        ic.fill(annulus(ic, 12, 15, r + 0.6, r), c1, tone=t if t == 3 else 2, seam="none")
    ic.fill(ic.m_ell(12, 15, 1.8, 1.8), c1, tone=4, seam="none")
    ic.fill(ic.m_rect(13, 6, 22, 24) & ((ic.PX % 3) == 0) & ic.filled & ~ic.m_ell(12, 15, 9, 9), c1, tone=2,
            seam="none")


@shape("rag")
def sh_rag(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "leather_strips":
        for k in range(3):
            pts = [(4 + k * 2, 8 + k * 6), (12, 6 + k * 6 + 3), (20, 9 + k * 6), (28 - k, 6 + k * 7)]
            ic.tube(pts, 1.6, c0, mat="leather", dt=k % 2, seam="full")
        return
    pts = [(4, 14), (8, 7), (15, 9), (21, 5), (28, 10), (26, 17), (28, 24), (20, 27), (13, 25), (6, 27),
           (7, 20)]
    m = ic.poly(pts, c0, mat="cloth", sh="sph", p=1.3)
    for a in ((9, 10, 14, 22), (16, 11, 22, 21), (20, 7, 24, 14)):
        ic.fill(ic.m_line(*a) & m, c0, tone=3, seam="none")
        ic.fill(ic.m_line(a[0] - 1, a[1], a[2] - 1, a[3]) & m, c0, tone=1, seam="none")
    fray = m & ~nb(m, 0, 1) & ((ic.PX % 2) == 0)
    ic.fill(nb(fray, 0, -1) & ~m, c0, tone=3, seam="none")
    if i == "rag_dirty":
        n = ic.hashn(8)
        ic.fill(m & (n > 0.7) & (ic.m_ell(19, 18, 7, 6) | ic.m_ell(10, 12, 4, 3)), c1, tone=2, seam="none")
        ic.fill(m & (n > 0.85), SOIL, tone=2, seam="none")


@shape("needle")
def sh_needle(ic, it):
    c0, c1 = it.c(0), it.c(1, ROPE)
    i = it.id
    if i == "tweezers":
        bx, by = 6.0, 26.0
        for v, d in ((-1, 0), (1, 1)):
            G = Fr(bx, by, -45 + v * 6)
            ic.poly([(0, -1.6), (24, -1.0), (28, 0), (0, 1.6)], c0, fr=G, mat="metal", dt=d)
            ic.fill(ic.m_rect(8, -1.6, 16, 1.6, fr=G) & ic.filled, c1, tone=2 + d, seam="none")
        ic.ell(bx, by, 2.2, 2.2, c0, mat="metal")
        return
    if i == "fish_hook":
        U = ic.m_ell(16, 21, 6.5, 6.5) & ~ic.m_ell(16, 21, 4.6, 4.6) & (ic.Y > 19)
        ic.fill(U, c0, "metal", n=ic.n_sph(16, 21, 6.5, 6.5))
        ic.seg(21.5, 21, 21.5, 7, 0.95, c0, mat="metal")
        ic.fill(annulus(ic, 21.5, 5.5, 2.0, 0.9), c0, "metal", n=ic.n_sph(21.5, 5.5, 2, 2))
        ic.seg(10, 21, 10.5, 15, 0.95, c0, mat="metal")
        ic.poly([(10.5, 13.5), (13, 17), (11, 17.5)], c0, mat="metal")
        ic.poly_line([(21, 4), (19, 1)], "#b8bcb8", tone=1)
        return
    if i == "suture_kit":
        ic.rect(3, 13, 22, 29, PAPER, r=1, mat="paper")
        ic.fill(ic.m_rect(3, 13, 22, 16), c1, tone=2, seam="none")
        ic.stamp(9, 20, [".a.", "aaa", ".a."], [PAPER, c1])
        arc = ic.m_ell(20, 13, 8, 8) & ~ic.m_ell(20, 13, 6.6, 6.6) & (ic.Y < 13)
        ic.fill(arc, c0, "metal", n=ic.n_sph(20, 13, 8, 8))
        ic.poly_line([(12, 13), (12, 18), (15, 22), (19, 24)], "#3a3a40", tone=1)
        return
    # sewing needle with thread
    F = D45(16, 16)
    dseg(ic, F, -15, 15, 0.8, c0, r1=0.6, mat="metal")
    dseg(ic, F, 15, 18, 0.6, c0, r1=0.15, mat="metal")
    ic.fill(ic.m_ell(*F.pt(-12, 0), 1.2, 1.2) & ~ic.m_px([F.pt(-12, 0)]), c0, tone=1, seam="none")
    ic.cut(ic.m_px([F.pt(-12, 0)]))
    ic.poly_line([F.pt(-12, 0), (6, 10), (8, 20), (5, 27), (12, 29)], CLOTH if len(it.cols) < 2 else c1, tone=1)


@shape("first_aid_kit")
def sh_first_aid_kit(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.fill(annulus(ic, 16, 9, 5, 3) & (ic.Y < 9), DARK, "plastic", n=ic.n_sph(16, 9, 5, 5))
    ic.rect(3, 8, 29, 28, c0, r=2.5, mat="plastic", sh="sph", p=2.6)
    ic.fill(ic.m_rect(3, 12, 29, 13), c0, tone=4, seam="none")
    ic.rect(13.5, 14, 18.5, 27, c1, mat="matte", seam="full")
    ic.rect(10, 17.5, 22, 22.5, c1, mat="matte", seam="none")
    ic.pxs([(5, 12), (26, 12)], STEEL_L, tone=1)


@shape("syringe")
def sh_syringe(ic, it):
    c0 = it.c(0, GLASS)
    F = D45(16, 16)
    dseg(ic, F, -18, -12, 0.7, DARK, mat="plastic")
    ic.poly([(-13, -3), (-11.5, -3), (-11.5, 3), (-13, 3)], DARK, fr=F, mat="plastic")
    ic.poly([(-11, -2.4), (7, -2.4), (7, 2.4), (-11, 2.4)], c0, fr=F, mat="glass", sh="cyly")
    ic.fill(ic.m_rect(-2, -2.4, 7, 2.4, fr=F), it.c(1, "#8a9a7a"), tone=2, seam="none")
    dseg(ic, F, 7, 10, 1.2, STEEL, mat="metal")
    dseg(ic, F, 10, 18, 0.45, STEEL_L, mat="metal")


@shape("tube")
def sh_tube(ic, it):
    c0, c1 = it.c(0, CREAM), it.c(1, "#8c4a42")
    F = D45(16, 16)
    ic.poly([(-14, -3), (8, -5), (8, 5), (-14, 3)], c0, fr=F, mat="plastic", sh="cyly")
    ic.fill(ic.m_rect(-14, -3, -11, 3, fr=F) & ((ic.PX % 2) == 0), c0, tone=3, seam="none", keep=True)
    ic.fill(ic.m_rect(-6, -4, 4, 4, fr=F), c1, tone=2, seam="none", keep=True)
    dseg(ic, F, 8, 14, 2.6, c1, mat="plastic")


@shape("spray")
def sh_spray(ic, it):
    c0, c1 = it.c(0, "#8c4a42"), it.c(1, STEEL)
    _can(ic, 9, 23, 9, 27, 2.0, c0, c1, (14, 22), mat="plastic")
    ic.poly([(11, 9), (21, 9), (18.5, 5), (13.5, 5)], c1, mat="metal", sh="cylx")
    ic.rect(14, 2, 18, 5, DARK, mat="plastic")
    ic.px(18, 3, OUT, tone=2)


# ------------------------------------------------------------------ tools / electronics / misc
@shape("cassette")
def sh_cassette(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.rect(3, 7, 29, 25, c0, r=1.5, mat="plastic")
    ic.rect(5, 9, 27, 18, c1, mat="paper", seam="full")
    if it.id.startswith("memory"):
        ic.poly_line([(7, 11), (9, 10), (11, 12), (13, 10), (15, 11), (17, 10), (19, 12), (22, 10)],
                     "#3a3040", tone=2)
    else:
        ic.fill(ic.m_rect(7, 10, 25, 11), c1, tone=3, seam="none")
    ic.rect(10, 12, 22, 16, "#2a2622", seam="full")
    for cx in (12.5, 19.5):
        ic.fill(annulus(ic, cx, 14, 2.0, 0.9), "#6b5a4a", tone=1, seam="none")
    ic.fill(ic.m_rect(13, 13, 19, 15), "#4a3a30", tone=2, seam="none", keep=True)
    ic.poly([(8, 25), (10, 20), (22, 20), (24, 25)], c0, mat="plastic", dt=-1, seam="full")
    for x in (11, 15, 19):
        ic.px(x, 22, OUT, tone=2)
    ic.pxs([(4, 8), (27, 8), (4, 23), (27, 23)], STEEL, tone=1)


@shape("radio")
def sh_radio(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.seg(24, 11, 29, 2, 0.6, STEEL, mat="metal")
    ic.fill(annulus(ic, 16, 11, 8, 6) & (ic.Y < 11), c1, "plastic", n=ic.n_sph(16, 11, 8, 8))
    ic.rect(3, 10, 29, 28, c0, r=2, mat="plastic")
    ic.ell(10, 20, 5.5, 5.5, c0, mat="plastic", seam="full", dt=1)
    ic.fill(ic.m_ell(10, 20, 5, 5) & ((ic.PX + ic.PY) % 2 == 0), c0, tone=4, seam="none")
    ic.rect(18, 13, 27, 18, "#b5ad8a", mat="glass", seam="full")
    ic.fill(ic.m_rect(19, 15, 26, 16) & ((ic.PX % 2) == 0), DARK, tone=1, seam="none")
    ic.line(22, 14, 22, 17, "#8c3a3a", tone=2)
    for cx in (20, 25):
        ic.ell(cx, 23, 2, 2, c1, mat="metal", seam="full")


@shape("battery")
def sh_battery(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "electronic_scrap":
        pts = [(3, 9), (24, 6), (29, 12), (27, 20), (29, 26), (6, 28), (4, 20), (6, 15)]
        m = ic.poly(pts, c0, mat="plastic")
        for a in ((6, 12, 20, 12), (8, 16, 8, 25), (12, 20, 25, 20), (20, 12, 20, 18), (14, 24, 26, 24)):
            ic.fill(ic.m_line(*a) & m, c1, tone=2, seam="none")
        ic.rect(10, 13, 17, 18, DARK, mat="plastic", seam="full")
        ic.rect(21, 8, 25, 14, "#4a5a6a", mat="plastic", seam="full")
        ic.rect(12, 22, 15, 27, "#3a4a6a", r=1, mat="plastic", sh="cylx", seam="full")
        ic.poly_line([(26, 15), (29, 13), (31, 15)], "#8c3a3a", tone=2)
        ic.poly_line([(25, 22), (29, 23)], COPPER, tone=1)
        return
    for k, (x, y) in enumerate(((7, 7), (17, 9))):
        m = ic.rect(x, y, x + 9, y + 20, c0, r=1.5, mat="plastic", sh="cylx", dt=k % 2)
        ic.fill(ic.m_rect(x, y, x + 9, y + 5) & m, c1, "metal", n=ic.n_cylx(x + 4.5, 4.5), seam="none")
        ic.rect(x + 3, y - 2, x + 6, y, STEEL_L, mat="metal")
        ic.stamp(x + 3, y + 10, [".a.", "aaa", ".a."], [c0, c1])
        ic.fill(ic.m_rect(x, y + 18, x + 9, y + 20) & m, STEEL, tone=2, seam="none")


@shape("flashlight")
def sh_flashlight(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "camping_lantern":
        ic.fill(annulus(ic, 16, 7, 5.5, 4) & (ic.Y < 7), DARK, "metal", n=ic.n_sph(16, 7, 5.5, 5.5))
        ic.rect(9, 6, 23, 10, c0, r=1.5, mat="plastic", sh="cylx")
        ic.rect(10, 10, 22, 23, c1, r=1.5, mat="glass", sh="cylx")
        ic.fill(ic.m_rect(12, 12, 20, 21), c1, tone=0, seam="none", keep=True)
        for x in (10, 15, 21):
            ic.fill(ic.m_rect(x, 10, x + 1, 23), c0, tone=3, seam="none")
        ic.rect(8, 23, 24, 29, c0, r=1.5, mat="plastic", sh="cylx")
        ic.px(16, 26, "#8c3a3a", tone=2)
        return
    F = D45(16, 16)
    dseg(ic, F, -16, 6, 2.4, c0, mat="metal", cont=1.2)
    for u in (-13, -11, -9, -7):
        ic.fill(ic.m_line(*F.pt(u, -2.5), *F.pt(u, 2.5)) & ic.filled, c0, tone=4, seam="none")
    ic.poly([(5, -2.4), (12, -4.0), (14, -4.0), (14, 4.0), (12, 4.0), (5, 2.4)], c0, fr=F, mat="metal",
            sh="cyly", cont=1.2)
    ic.fill(ic.m_ell(14.5, 0, 1.4, 3.6, F), "#d8cfa0", "glass", n=ic.n_sph(14.5, 0, 1.4, 3.6, F))
    ic.fill(ic.m_px([F.pt(-1, -2.4)]) | ic.m_px([F.pt(0, -2.4)]), c1, tone=1, seam="none")


@shape("lighter")
def sh_lighter(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "ferro_rod":
        F = D45(16, 16)
        dseg(ic, F, -16, -5, 2.4, c1, mat="plastic")
        dseg(ic, F, -5, 14, 1.3, c0, mat="metal")
        ic.fill(annulus(ic, *F.pt(-17.5, 0), 2.0, 0.9), c1, tone=2, seam="none")
        G = Fr(22, 23, 20)
        ic.poly([(-6, -1.6), (5, -1.6), (5, 1.6), (-6, 1.6)], STEEL_L, fr=G, mat="metal")
        ic.poly_line([F.pt(-17.5, 2), (12, 26), (16, 24)], "#8c3a3a", tone=2)
        return
    m = ic.rect(10, 11, 22, 29, c0, r=2, mat="plastic", sh="cylx")
    ic.fill(m & (ic.Y < 16), c0, tone=3, seam="none")
    ic.rect(10, 6, 22, 12, c1, mat="metal", sh="cylx")
    ic.fill(ic.m_rect(14, 7, 21, 11) & ((ic.PX + ic.PY) % 2 == 0), c1, tone=4, seam="none")
    ic.ell(12, 8, 2.5, 2.5, IRON, mat="metal", seam="full")
    ic.fill(ic.m_rect(10, 8, 14, 9), IRON, tone=4, seam="none", keep=True)
    ic.rect(17, 12, 22, 14, c1, mat="metal", seam="full")


@shape("matches")
def sh_matches(ic, it):
    c0, c1 = it.c(0), it.c(1)
    box3(ic, 3, 15, 23, 28, 4, c0)
    ic.fill(ic.m_rect(3, 15, 23, 28) & (ic.Y > 25), "#4a3a30", tone=2, seam="none")
    ic.poly([(9, 15), (13, 11), (29, 11), (25, 15)], PAPER, tone=1, seam="full")
    ic.poly([(25, 15), (29, 11), (29, 16), (25, 20)], PAPER, tone=3, seam="none")
    for k in range(5):
        a = (10 + k * 3, 14)
        b = (16 + k * 3, 5 + (k % 2))
        ic.seg(a[0], a[1], b[0], b[1], 0.65, WOOD_L, mat="wood")
        ic.ell(b[0], b[1], 1.3, 1.3, c1, mat="plastic")
    ic.rect(6, 18, 18, 22, c1, mat="paper", seam="full")


@shape("candle")
def sh_candle(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "jar_lantern":
        ic.fill(annulus(ic, 16, 9, 7.5, 6.5) & (ic.Y < 8), STEEL, "metal", n=ic.n_sph(16, 9, 7.5, 7.5))
        m = ic.rect(8, 9, 24, 29, c0, r=3, mat="glass", sh="cylx")
        ic.rect(12.5, 17, 19.5, 28, BONE, mat="matte", sh="cylx", seam="full")
        ic.fill(ic.m_ell(16, 14, 5, 5.5) & m, c1, tone=0, seam="none")
        ic.ell(16, 14, 1.6, 2.6, c1, mat="plastic", seam="none", dt=-1)
        ic.rect(7.5, 8, 24.5, 11, STEEL, mat="metal", sh="cylx", seam="full")
        ic.fill(ic.m_line(10, 12, 10, 26) & m, c0, tone=0, seam="none")
        return
    ic.ell(16, 27, 10, 3, BRASS, mat="metal")
    m = ic.rect(11, 9, 21, 27, c0, mat="matte", sh="cylx")
    ic.ell(16, 9, 5, 1.8, c0, sh="flat", tone=1, seam="none")
    for (x, h) in ((12, 5), (19, 8), (15, 3)):
        ic.rect(x, 9, x + 2, 9 + h, c0, r=1, mat="matte", sh="cylx", seam="none", dt=-1)
    ic.line(16, 5, 16, 8, DARK, tone=1)
    ic.seg(16, 27, 26, 23, 1.0, BRASS, mat="metal")


@shape("pot")
def sh_pot(ic, it):
    c0, c1 = it.c(0), it.c(1)
    for x in (3.5, 28.5):
        ic.fill(annulus(ic, x, 15, 2.6, 1.2), c1, "metal", n=ic.n_sph(x, 15, 2.6, 2.6))
    _can(ic, 5, 27, 12, 26, 3.2, c0, None, ridges=False)
    ic.ell(16, 12, 11, 3.2, c0, mat="metal", seam="shadow")
    ic.ell(16, 11.5, 9, 2.4, c0, sh="flat", tone=1, seam="none")
    ic.rect(13.5, 7, 18.5, 11, c1, r=1.5, mat="plastic", sh="cylx")
    ic.fill(ic.m_rect(5, 25, 27, 30) & ic.filled & (ic.hashn(6) > 0.75), c0, tone=4, seam="none")


@shape("fishing_rod")
def sh_fishing_rod(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    if it.id == "makeshift_fishing_rod":
        _handle(ic, F, -18, 18, c0, r=1.1, r1=0.7)
        dseg(ic, F, -12, -6, 2.0, c1, mat="cloth")
        _wraps(ic, F, -12, -6, c1, step=1.2, r=2.0, tone=4)
        tip = F.pt(18, 0)
        ic.poly_line([tip, (29, 18), (28, 24)], "#a8aca8", tone=1)
        ic.fill(annulus(ic, 27, 25, 1.6, 0.6) & (ic.X < 27.5), STEEL, tone=1, seam="none")
        return
    dseg(ic, F, -18, -8, 1.5, c1, mat="cloth", cont=0.8, noise=0.25)
    dseg(ic, F, -8, 19, 0.8, c0, r1=0.5, mat="plastic")
    cx, cy = F.pt(-9, 3.5)
    ic.ell(cx, cy, 3.4, 3.4, STEEL, mat="metal", seam="full")
    ic.fill(annulus(ic, cx, cy, 1.6, 0.6), STEEL, tone=4, seam="none")
    tip = F.pt(19, 0)
    ic.poly_line([tip, (29, 16), (28, 22)], "#a8aca8", tone=1)
    ic.ell(28, 23, 1.6, 2.0, "#8c3a3a", mat="plastic")


@shape("key")
def sh_key(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    blade = [(-2, -2), (13, -2), (15, -0.5), (15, 2), (-2, 2)]
    ic.poly(blade, c0, fr=F, mat="metal")
    U, V = F.loc(ic.X, ic.Y)
    notch = ic.m_poly(blade, F) & (V > 0.3) & ((np.floor(U / 2.0) % 2) == 0) & (U > 1)
    ic.cut(notch)
    ic.fill(ic.m_line(*F.pt(0, -0.6), *F.pt(13, -0.6)) & ic.filled, c0, tone=3, seam="none")
    head = ic.m_rect(-12, -5, -1, 5, r=3, fr=F)
    ic.fill(head, c1, "plastic", n=ic.n_sph(-6.5, 0, 5.5, 5, F))
    ic.fill(ic.m_rect(-7, -2, -4, 2, r=1, fr=F), c1, tone=1, seam="none")
    ic.cut(ic.m_ell(-10, 0, 1.2, 1.2, F))
    ring = annulus(ic, *F.pt(-14.5, 0), 3.6, 2.4)
    ic.fill(ring, STEEL, "metal", n=ic.n_sph(*F.pt(-14.5, 0), 3.6, 3.6))


@shape("watch")
def sh_watch(ic, it):
    c0, c1 = it.c(0), it.c(1)
    rig = it.id == "noise_maker"
    for x in (9, 23):
        ic.ell(x, 8, 4, 3.5, STEEL if not rig else c0, mat="metal")
    ic.seg(10, 26, 7, 29, 1.0, c0, mat="metal")
    ic.seg(22, 26, 25, 29, 1.0, c0, mat="metal")
    ic.ell(16, 18, 10.5, 10.5, c0, mat="metal" if not rig else "plastic")
    face_col = c1 if not rig else BONE
    ic.ell(16, 18, 7.5, 7.5, face_col, mat="paper", seam="full")
    for a in range(0, 360, 90):
        x = 16 + 6 * math.cos(math.radians(a))
        y = 18 + 6 * math.sin(math.radians(a))
        ic.px(x, y, DARK, tone=1)
    ic.line(16, 18, 16, 13, DARK, tone=1)
    ic.line(16, 18, 19, 19, DARK, tone=1)
    if rig:
        ic.rect(3, 17, 29, 21, "#8a8a80", mat="cloth", seam="full")
        ic.rect(18, 22, 26, 29, c1, r=1, mat="plastic", seam="full")
        ic.poly_line([(4, 19), (2, 24), (6, 28), (18, 26)], "#8c3a3a", tone=2)
        ic.poly_line([(28, 19), (30, 24), (26, 27)], "#4f6a8a", tone=2)


@shape("map")
def sh_map(ic, it):
    c0, c1 = it.c(0), it.c(1)
    xs = [3, 10, 17, 24, 30]
    for k in range(4):
        y0 = 6 if k % 2 == 0 else 8
        y1 = 26 if k % 2 == 0 else 28
        nxt0 = 8 if k % 2 == 0 else 6
        nxt1 = 28 if k % 2 == 0 else 26
        ic.poly([(xs[k], y0), (xs[k + 1], nxt0), (xs[k + 1], nxt1), (xs[k], y1)], c0, mat="paper",
                tone=1 if k % 2 == 0 else 3, seam="none")
    allm = ic.filled.copy()
    ic.fill(allm & (ic.m_ell(9, 12, 5, 4) | ic.m_ell(24, 22, 5, 3.5)), c1, tone=2, seam="none")
    ic.fill(allm & ic.m_line(4, 20, 29, 13), "#8c4a42", tone=2, seam="none")
    ic.fill(allm & ic.m_line(14, 7, 18, 27), DARK, tone=1, seam="none")
    ic.fill(allm & (ic.m_line(4, 25, 12, 22) | ic.m_line(12, 22, 16, 25)), "#4f6a8a", tone=2, seam="none")
    ic.stamp(20, 9, ["a.a", ".a.", "a.a"], [c0, "#7a2e26"])


@shape("tarp")
def sh_tarp(ic, it):
    c0, c1 = it.c(0), it.c(1)
    for k, (y, dx) in enumerate(((20, 0), (14, 1), (8, 2))):
        ic.rect(4 + dx, y, 28 - dx, y + 7, c0, r=3, mat="plastic", sh="cyly", dt=k % 2)
        ic.fill(ic.m_rect(4 + dx, y + 5, 28 - dx, y + 7) & ic.filled, c1, tone=2, seam="none")
    for x in (7, 24):
        ic.fill(annulus(ic, x, 11, 1.4, 0.6), STEEL_L, tone=1, seam="none")
    ic.rect(14, 6, 17, 28, ROPE, mat="cloth", seam="full")


@shape("car_battery")
def sh_car_battery(ic, it):
    c0, c1 = it.c(0), it.c(1)
    box3(ic, 3, 11, 24, 28, 5, c0, mat="plastic", cont=1.0)
    ic.fill(ic.m_rect(3, 20, 24, 23), "#c9b070", tone=3, seam="none")
    for (x, col) in ((8, c1), (21, DARK)):
        ic.rect(x - 1.5, 5, x + 2.5, 10, col, r=1, mat="metal", sh="cylx")
        ic.ell(x + 0.5, 5, 2, 1, col, sh="flat", tone=1, seam="none")
    ic.stamp(6, 14, [".a.", "aaa", ".a."], [c0, c1])
    ic.stamp(19, 15, ["aaa"], [c0, BONE])
    ic.seg(10, 9, 20, 9, 0.7, DARK, mat="rubber")


@shape("tire")
def sh_tire(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.ell(18, 16, 11, 13.5, c0, mat="rubber", dt=1)
    ic.fill(ic.m_ell(18, 16, 11, 13.5) & ((ic.PY % 2) == 0) & (ic.X > 22), c0, tone=4, seam="none")
    outer = ic.m_ell(14, 16, 11, 13.5)
    ic.fill(outer, c0, "rubber", n=ic.n_sph(14, 16, 11, 13.5, p=2))
    ic.fill(ic.m_ell(14, 16, 6.2, 7.8), c1, "metal", n=ic.n_sph(14, 16, 6.2, 7.8), seam="full")
    ic.fill(ic.m_ell(14, 16, 2.4, 3.0), c1, tone=4, seam="none")
    for a in range(0, 360, 72):
        ic.px(14 + 4.2 * math.cos(math.radians(a)), 16 + 5.2 * math.sin(math.radians(a)), c1, tone=4)
    ic.fill(outer & ~ic.m_ell(14, 16, 9.8, 12.2) & ((ic.PX + ic.PY) % 3 == 0), c0, tone=4, seam="none")


@shape("spark_plug")
def sh_spark_plug(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    dseg(ic, F, -17, -14, 1.2, STEEL, mat="metal")
    dseg(ic, F, -14, 0, 2.3, c0, r1=2.6, mat="plastic")
    for u in (-12, -10, -8, -6):
        ic.fill(ic.m_line(*F.pt(u, -2.4), *F.pt(u, 2.4)) & ic.filled, c0, tone=3, seam="none")
    ic.poly([(0, -4), (5, -4), (5, 4), (0, 4)], c1, fr=F, mat="metal")
    dseg(ic, F, 5, 13, 2.2, c1, mat="metal", cap=False)
    for u in (6, 8, 10, 12):
        ic.fill(ic.m_line(*F.pt(u, -2.2), *F.pt(u + 1, 2.2)) & ic.filled, c1, tone=4, seam="none")
    dseg(ic, F, 13, 16, 0.7, STEEL_L, mat="metal")
    ic.poly([(15, 0), (17, 0), (17, 3), (15.5, 3)], STEEL, fr=F, mat="metal")


@shape("generator_part")
def sh_generator_part(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "generator_parts":
        ic.rect(4, 6, 13, 18, COPPER, r=1, mat="metal", sh="cylx")
        ic.fill(ic.m_rect(4, 6, 13, 18) & ((ic.PY % 2) == 0), COPPER, tone=3, seam="none", keep=True)
        ic.rect(3, 5, 14, 7, c0, mat="metal")
        ic.rect(3, 17, 14, 19, c0, mat="metal")
        gear = ic.m_ell(22, 11, 6, 6) & ~(ic.m_ell(22, 11, 6, 6) & ~ic.m_ell(22, 11, 4.8, 4.8) &
                                          ((np.floor(np.degrees(np.arctan2(ic.Y - 11, ic.X - 22)) / 30) % 2) == 0))
        ic.fill(gear, c0, "metal", n=ic.n_sph(22, 11, 6, 6))
        ic.cut(ic.m_ell(22, 11, 1.6, 1.6))
        ic.rect(9, 20, 27, 28, c1, r=2, mat="plastic", sh="cyly")
        ic.fill(ic.m_rect(11, 20, 25, 28) & ((ic.PX % 2) == 0), c1, tone=4, seam="none", keep=True)
        return
    # portable generator: tube frame, tank, engine, panel
    ic.rect(3, 9, 29, 28, c1, r=2, mat="metal")
    ic.cut(ic.m_rect(5, 11, 27, 26))
    ic.rect(6, 14, 18, 25, IRON, mat="metal", sh="cylx")
    ic.fill(ic.m_rect(6, 15, 18, 24) & ((ic.PY % 2) == 0), IRON, tone=4, seam="none", keep=True)
    ic.rect(18, 14, 26, 25, c0, mat="plastic", seam="full")
    for (x, y) in ((20, 17), (23, 17)):
        ic.rect(x, y, x + 2, y + 3, BONE, mat="plastic", seam="full")
    ic.px(21, 22, "#8c3a3a", tone=1)
    ic.rect(5, 5, 27, 13, c0, r=3, mat="plastic", sh="sph", p=2.4)
    ic.rect(21, 3, 25, 6, DARK, r=1, mat="plastic", sh="cylx")


@shape("sewing_kit")
def sh_sewing_kit(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(3, 12), (26, 4), (29, 10), (6, 18)], c0, mat="plastic", dt=1)
    ic.rect(3, 15, 29, 28, c0, r=2, mat="plastic")
    ic.rect(5, 15, 27, 24, c1, mat="cloth", seam="full", dt=1)
    for k, (x, col) in enumerate(((7, "#8c3a3a"), (12, "#4f6a8a"), (17, "#5d6b4a"))):
        ic.rect(x, 16, x + 4, 23, col, mat="cloth", sh="cylx", seam="full")
        ic.rect(x - 0.5, 15.5, x + 4.5, 17, WOOD_L, mat="wood", seam="none")
        ic.rect(x - 0.5, 22, x + 4.5, 23.5, WOOD_L, mat="wood", seam="none")
    ic.ell(24, 19, 2.6, 2.6, "#8c4a42", mat="cloth")
    ic.line(22, 15, 26, 21, STEEL_L, tone=0)


@shape("thread")
def sh_thread(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.rect(8, 8, 24, 26, c1, mat="cloth", sh="cylx", cont=0.9)
    ic.fill(ic.m_rect(8, 8, 24, 26) & ((ic.PY % 2) == 0), c1, tone=3, seam="none", keep=True)
    for y in (5.5, 26):
        ic.rect(6, y, 26, y + 2.5, c0, r=1, mat="wood", sh="cylx", seam="full")
    ic.ell(16, 5.5, 10, 1.6, c0, sh="flat", tone=1, seam="none")
    ic.ell(16, 5.5, 2, 1, c0, tone=4, sh="flat", seam="none")
    ic.poly_line([(24, 18), (28, 20), (27, 26), (30, 29)], c1, tone=1)


@shape("walkie_talkie")
def sh_walkie_talkie(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.rect(18, 1, 21, 10, c0, r=1.2, mat="rubber", sh="cylx")
    ic.rect(12, 5, 15, 9, c0, mat="plastic")
    ic.rect(9, 8, 23, 30, c0, r=2, mat="plastic")
    ic.rect(7.5, 13, 9.5, 20, c1, mat="rubber", seam="full")
    ic.rect(11, 11, 21, 15, "#7a8a6a", mat="glass", seam="full")
    ic.fill(ic.m_rect(12, 12, 18, 13), "#7a8a6a", tone=0, seam="none")
    for y in range(18, 28, 2):
        ic.fill(ic.m_rect(11, y, 21, y + 1), c0, tone=4, seam="none")
    ic.rect(22.5, 12, 24.5, 26, c1, mat="rubber", seam="full")


@shape("toolbox")
def sh_toolbox(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.fill(annulus(ic, 16, 9, 6, 4.2) & (ic.Y < 9), c1, "metal", n=ic.n_sph(16, 9, 6, 6))
    ic.rect(9, 7, 11, 11, c1, mat="metal")
    ic.rect(21, 7, 23, 11, c1, mat="metal")
    ic.poly([(5, 15), (8, 10), (24, 10), (27, 15)], c0, mat="metal", seam="full")
    ic.rect(3, 15, 29, 28, c0, r=1, mat="metal", sh="cyly", cont=1.0)
    ic.fill(ic.m_rect(3, 15, 29, 16), c0, tone=4, seam="none")
    for x in (7, 23):
        ic.rect(x, 14, x + 3, 19, c1, mat="metal", seam="full")
    ic.fill(ic.filled & (ic.rid == ic._r(c0)) & (ic.hashn(19) > 0.965), STEEL, tone=2, seam="none")


@shape("bucket")
def sh_bucket(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "rain_barrel_kit":
        for k in range(2):
            ic.poly([(21 + 3 * k, 29), (24 + 3 * k, 29), (29 + 2 * k, 6), (26.5 + 2 * k, 6)], c1, mat="wood",
                    grain=(Fr(0, 0, -78), 0.3))
        m = ic.m_rect(4, 8, 22, 28) | ic.m_ell(13, 28, 9, 2.5)
        ic.fill(m, c0, "plastic", n=ic.n_cylx(13, 9))
        for y in (12, 22):
            ic.shade(ring_lower(ic, 13, y, 9, 2.5) & m, 1)
        ic.ell(13, 8, 9, 2.5, c0, sh="flat", tone=1, seam="shadow")
        ic.ell(13, 8, 6.5, 1.5, c0, sh="flat", tone=4, seam="none")
        ic.rect(9, 23, 12, 26, BRASS, mat="metal", seam="full")
        return
    ic.fill(annulus(ic, 16, 10, 12.5, 11.5, ry_out=9, ry_in=8) & (ic.Y < 10), c1, tone=2, seam="none")
    body = ic.m_poly([(5, 10), (27, 10), (24, 28), (8, 28)]) | ic.m_ell(16, 28, 8, 2.2)
    ic.fill(body, c0, "plastic", n=ic.n_cylx(16, 11))
    for y in (14, 23):
        ic.shade(ring_lower(ic, 16, y, 10, 2.6) & body, 1)
    ic.ell(16, 10, 11, 3, c0, sh="flat", tone=1, seam="shadow")
    ic.ell(16, 10.4, 9.2, 2.1, c0, sh="flat", tone=4, seam="none")
    for x in (5, 27):
        ic.ell(x, 11, 1.2, 1.2, c1, mat="metal")


@shape("sheet_cloth")
def sh_sheet_cloth(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "towel":
        ic.rect(4, 8, 28, 26, c0, r=2, mat="knit", sh="cyly")
        for y in (11, 22):
            ic.fill(ic.m_rect(4, y, 28, y + 2) & ic.filled, c0, tone=0, seam="none")
        ic.fill(ic.m_rect(4, 26, 28, 28) & ((ic.PX % 2) == 0), c0, tone=3, seam="none")
        ic.fill(ic.m_rect(24, 8, 28, 26) & ic.filled, c0, tone=3, seam="none")
        return
    for k, y in enumerate((20, 14, 8)):
        ic.rect(4 + k, y, 28 - k, y + 7, c0, r=2.5, mat="cloth", sh="cyly", cont=0.7)
        ic.fill(ic.m_rect(4 + k, y + 4, 28 - k, y + 5) & ic.filled, c1, tone=2, seam="none")


@shape("stone")
def sh_stone(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "campfire_kit":
        for k in range(3):
            a = -60 + 60 * k
            G = Fr(16, 17, a)
            dseg(ic, G, -10, 10, 1.4, WOOD_D, mat="wood", grain=(G, 0.3))
        for a in range(0, 360, 45):
            x = 16 + 11 * math.cos(math.radians(a + 20))
            y = 18 + 7 * math.sin(math.radians(a + 20))
            ic.ell(x, y, 3.2, 2.6, c0, mat="stone")
        return
    rng = random.Random(it.h)
    pts = []
    for k in range(9):
        a = math.radians(k * 40 + rng.uniform(-8, 8))
        r = rng.uniform(10, 12.5)
        pts.append((16 + r * math.cos(a), 17 + r * 0.75 * math.sin(a)))
    m = ic.poly(pts, c0, mat="stone", sh="sph", p=1.3)
    ic.fill(ic.m_line(11, 12, 18, 16) & m, c1, tone=3, seam="none")
    ic.fill(ic.m_line(18, 16, 22, 22) & m, c1, tone=3, seam="none")
    ic.fill(ic.m_line(10, 13, 17, 17) & m, c0, tone=0, seam="none")


@shape("trap")
def sh_trap(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(2, 24), (22, 24), (29, 19), (9, 19)], c1, mat="wood", grain=(Fr(0, 0, 0), 0.3))
    ic.rect(2, 24, 22, 27, c1, mat="wood", dt=1)
    cage = ic.m_poly([(3, 23), (21, 23), (21, 10), (3, 10)]) | ic.m_poly([(3, 10), (9, 5), (27, 5), (21, 10)]) | \
        ic.m_poly([(21, 10), (27, 5), (27, 19), (21, 23)])
    wires = cage & (((ic.PX % 3) == 0) | ((ic.PY % 3) == 1))
    wires |= cage & ~nb(cage, 1, 0) | cage & ~nb(cage, -1, 0) | cage & ~nb(cage, 0, -1)
    ic.fill(wires, c0, tone=1, seam="none")
    ic.fill(wires & (ic.X > 21), c0, tone=3, seam="none")
    ic.poly([(3, 10), (3, 23), (-1, 26), (-1, 13)], c0, mat="metal", seam="full")


@shape("watering_can")
def sh_watering_can(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.fill(annulus(ic, 13, 12, 7.5, 5.5) & (ic.Y < 12), c0, "metal", n=ic.n_sph(13, 12, 7.5, 7.5))
    ic.seg(19, 22, 27, 10, 1.4, c0, mat="metal")
    ic.ell(28, 8.5, 2.6, 2.0, c1, mat="metal")
    _can(ic, 4, 21, 13, 27, 2.4, c0, None, ridges=False)
    ic.shade(ring_lower(ic, 12.5, 20, 8.5, 2.4) & ic.filled, 1)


@shape("fuel_can")
def sh_fuel_can(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.poly([(21, 9), (26, 6), (26, 26), (21, 29)], c0, tone=3, seam="none")
    body = ic.rect(5, 9, 22, 29, c0, r=2, mat="plastic")
    for a, b in (((8, 13), (19, 25)), ((19, 13), (8, 25))):
        ic.fill(ic.m_line(a[0], a[1], b[0], b[1]) & body, c0, tone=1, seam="none")
        ic.fill(ic.m_line(a[0] + 1, a[1], b[0] + 1, b[1]) & body, c0, tone=3, seam="none")
    ic.rect(7, 4, 21, 10, c1, r=1.2, mat="plastic")
    ic.cut(ic.m_rect(9, 6, 13, 8) | ic.m_rect(15, 6, 19, 8))
    ic.poly([(19, 9), (22, 5), (25, 4.5), (25, 8), (22, 10)], c1, mat="metal")
    ic.rect(23, 2.5, 27, 5.5, c1, r=1, mat="metal")
    if "empty" in it.id:
        ic.fill(body & (ic.hashn(14) > 0.88), RUST, tone=2, seam="none")
        ic.fill(body & (ic.hashn(15) > 0.93), RUST, tone=4, seam="none")


@shape("seed_packet")
def sh_seed_packet(ic, it):
    c0, c1 = it.c(0), it.c(1)
    crop = it.data("seed", "crop", "") or it.id.replace("seeds_", "")
    ic.rect(6, 4, 26, 29, c1, mat="paper")
    ic.fill(ic.m_rect(6, 4, 26, 7), c1, tone=3, seam="none")
    ic.fill(ic.m_rect(6, 6, 26, 7) & ((ic.PX % 2) == 0), c1, tone=4, seam="none")
    win = ic.m_rect(8, 9, 24, 22, r=1.5)
    ic.fill(win, mix(c1, "#e8e4d8", 0.5), tone=1, seam="full")
    ic.fill(win & (ic.Y > 19), SOIL, tone=2, seam="none")
    cx, cy = 16, 15
    if crop == "tomato":
        ic.ell(cx, cy + 1, 4.8, 4, c0, mat="plastic", seam="full")
        ic.stamp(cx - 2, cy - 3, ["a.a.a", ".aaa."], [c0, LEAF])
    elif crop == "potato":
        ic.ell(cx - 1, cy + 1, 5, 3.6, c0, mat="organic", seam="full", noise=0.2)
        ic.pxs([(cx - 3, cy), (cx + 1, cy + 2)], c1, tone=4)
    elif crop == "cabbage":
        ic.ell(cx, cy + 0.5, 5, 4.6, c0, mat="organic", seam="full")
        ic.fill(annulus(ic, cx - 1, cy, 3.2, 2.2) & ic.m_ell(cx, cy + 0.5, 5, 4.6), c0, tone=1, seam="none")
    elif crop == "carrot":
        ic.tube([(cx - 4, cy - 2), (cx + 4, cy + 4)], [2.3, 0.6], c0, mat="organic", seam="full")
        ic.stamp(cx - 7, cy - 6, ["a..a", ".aa.", "a.aa"], [c0, LEAF])
    elif crop == "corn":
        ic.ell(cx, cy, 2.4, 5, c0, mat="organic", seam="full")
        ic.fill(ic.m_ell(cx, cy, 2.4, 5) & ((ic.PX + ic.PY) % 2 == 0), c0, tone=3, seam="none")
        ic.poly([(cx - 1, cy + 5), (cx - 6, cy - 2), (cx - 2, cy + 2)], LEAF, mat="organic", seam="full")
        ic.poly([(cx + 1, cy + 5), (cx + 6, cy - 1), (cx + 2, cy + 2)], LEAF, mat="organic", seam="full")
    elif crop == "strawberry":
        ic.poly([(cx - 5, cy - 2), (cx + 5, cy - 2), (cx + 3, cy + 3), (cx, cy + 6), (cx - 3, cy + 3)], c0,
                mat="plastic", sh="sph", seam="full")
        ic.fill(ic.m_rect(cx - 4, cy - 1, cx + 4, cy + 5) & ((ic.PX + ic.PY) % 3 == 0) & ic.filled &
                (ic.rid == ic._r(c0)), BONE, tone=2, seam="none")
        ic.stamp(cx - 3, cy - 4, ["a.a.a.", ".aaaa."], [c0, LEAF])
    else:
        ic.ell(cx, cy, 4, 4, c0, mat="organic", seam="full")
    for y in (24, 26):
        ic.fill(ic.m_rect(9, y, 23 - (y % 4), y + 1), c1, tone=4, seam="none")
    for k in range(3 + it.hb(3)):
        x = 24 + (k % 2) * 3
        y = 27 - k * 1.5
        ic.ell(x + 2, y, 1.1, 0.9, "#8a6a44", mat="organic")


# ------------------------------------------------------------------ materials
@shape("plank")
def sh_plank(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = D45(16, 16)
    if it.id == "splint":
        for v in (-3.2, 3.2):
            ic.poly([(-15, v - 1.8), (15, v - 1.8), (15, v + 1.8), (-15, v + 1.8)], c0, fr=F, mat="wood",
                    grain=(F, 0.3), seam="full")
        for u in (-8, 7):
            ic.poly([(u - 2, -6), (u + 2, -6), (u + 2, 6), (u - 2, 6)], c1, fr=F, mat="cloth", seam="full")
            _wraps(ic, F, u - 1.5, u + 1, c1, step=1.5, r=5.5, tone=3)
        return
    ic.poly([(-19, -3.6), (18, -3.6), (18, 3.6), (-19, 3.6)], c0, fr=F, mat="wood", grain=(F, 0.45))
    ic.poly([(16.5, -3.6), (18, -3.6), (18, 3.6), (16.5, 3.6)], c1, fr=F, mat="wood", seam="none")
    for u in (-14, 12):
        ic.fill(ic.m_px([F.pt(u, -1.5), F.pt(u, 1.5)]), c0, tone=4, seam="none")


@shape("log")
def sh_log(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "firewood":
        for k, (x, y) in enumerate(((10, 21), (22, 21), (16, 12))):
            F = Fr(x, y, -20)
            ic.poly([(-6, -4), (6, -4.5), (7, 4), (-6, 4.5)], c0, fr=F, mat="wood", grain=(F, 0.4))
            ic.poly([(-9, 0), (-6, -4.5), (-4, 0), (-6, 4.5)], c1, fr=F, mat="wood", seam="full")
            ic.fill(ic.m_line(*F.pt(-7, -1), *F.pt(-5, 2)) & ic.filled, c1, tone=3, seam="none")
        return
    F = D45(16, 16)
    dseg(ic, F, -16, 12, 5.2, c0, mat="wood", grain=(F, 0.5), noise=0.15, cap=False)
    U, V = F.loc(ic.X, ic.Y)
    ic.fill(ic.filled & ((np.floor(V + 0.5) % 3) == 0) & (ic.hashn(2) > 0.4), c0, tone=4, seam="none")
    cx, cy = F.pt(12, 0)
    end = ic.m_ell(0, 0, 2.2, 5.2, Fr(cx, cy, -45))
    ic.fill(end, c1, "wood", n=None)
    ic.fill(end & ~ic.m_ell(0, 0, 1.4, 3.6, Fr(cx, cy, -45)), c1, tone=3, seam="none")
    ic.fill(ic.m_ell(0, 0, 0.8, 1.6, Fr(cx, cy, -45)), c1, tone=3, seam="none")
    ic.fill(ic.m_ell(0, 0, 4.0, 3.0, Fr(*F.pt(-16, 0), -45)), c0, tone=3, seam="none", keep=True)


@shape("branch")
def sh_branch(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    F = D45(16, 16)
    if i == "wooden_club":
        dseg(ic, F, -17, 16, 1.3, c0, r1=3.6, mat="wood", grain=(F, 0.4))
        for u, v in ((4, -3.2), (10, 3.6), (14, -3.2)):
            ic.ell(*F.pt(u, v), 1.6, 1.6, c1, mat="wood")
        _wraps(ic, F, -16, -9, CLOTH, step=2, r=1.8, tone=3)
        return
    if i == "torch_improvised":
        dseg(ic, F, -18, 10, 1.3, c0, mat="wood", grain=(F, 0.3))
        dseg(ic, F, 6, 16, 3.4, c1, r1=2.6, mat="cloth")
        _wraps(ic, F, 6.5, 15, c1, step=2.0, r=3.6, tone=4)
        U, V = F.loc(ic.X, ic.Y)
        ic.fill(ic.filled & (U > 13), "#2e2a26", tone=2, seam="none")
        return
    ic.tube([F.pt(-18, 0.5), F.pt(-6, -0.5), F.pt(6, 0.8), F.pt(18, 0)], [1.6, 1.4, 1.2, 0.8], c0,
            mat="wood", grain=(F, 0.3))
    ic.tube([F.pt(-4, 0), F.pt(4, -5), F.pt(9, -8)], [1.0, 0.8, 0.6], c0, mat="wood")
    ic.tube([F.pt(6, 0.5), F.pt(11, 5)], [0.9, 0.6], c0, mat="wood")
    for (u, v) in ((9, -8), (11, 5), (18, 0)):
        ic.ell(*F.pt(u, v), 2.2, 1.7, LEAF, mat="organic", seam="full")


@shape("nails", "screws")
def sh_nails(ic, it):
    c0 = it.c(0)
    screws = it.shape == "screws"
    spots = ((10, 10, 70), (21, 9, 115), (12, 21, 25), (22, 21, 160))
    for k, (x, y, a) in enumerate(spots):
        G = Fr(x, y, a + it.hb(16, k) - 8)
        dseg(ic, G, -7, 6, 1.2 if screws else 1.0, c0, r1=0.35, mat="metal")
        if screws:
            U, V = G.loc(ic.X, ic.Y)
            ic.fill(ic.filled & (np.abs(V) < 1.6) & (U > -6) & (U < 5) & ((np.floor(U) % 2) == 0), c0,
                    tone=4, seam="none")
        hx, hy = G.pt(-7.5, 0)
        H = Fr(hx, hy, a + it.hb(16, k) - 8)
        hm = ic.m_rect(-1.0, -2.8, 1.0, 2.8, r=0.9, fr=H) if not screws else ic.m_ell(0, 0, 1.6, 3.0, H)
        ic.fill(hm, c0, "metal", n=ic.n_sph(hx, hy, 2.8, 2.8))


@shape("metal_sheet")
def sh_metal_sheet(ic, it):
    c0, c1 = it.c(0), it.c(1)
    if it.id == "scrap_metal":
        ic.poly([(3, 18), (12, 10), (18, 14), (14, 22), (6, 25)], c1, mat="metal", sh="sph")
        ic.poly([(14, 8), (26, 4), (29, 13), (22, 17), (17, 13)], c0, mat="metal", sh="sph")
        ic.poly([(12, 22), (22, 19), (28, 25), (17, 29)], c1, mat="metal", sh="sph", dt=1)
        ic.fill(ic.filled & (ic.hashn(33) > 0.8), RUST, tone=2, seam="none")
        ic.seg(4, 27, 12, 29, 0.9, IRON, mat="metal")
        return
    pts = [(3, 12), (20, 5), (29, 18), (12, 26)]
    m = ic.poly(pts, c0, mat="metal")
    q = (ic.X * 17 - ic.Y * 7) / 18.4
    band = np.floor(q / 2.0) % 2 == 0
    ic.fill(m & band, c0, tone=1, seam="none")
    ic.fill(m & ~band, c0, tone=3, seam="none")
    ic.fill(m & (np.abs((q / 2.0) - np.round(q / 2.0)) < 0.2) & band, c0, tone=0, seam="none")
    ic.poly([(12, 26), (29, 18), (29, 20), (12, 28)], c1, mat="metal", seam="none")
    ic.fill(m & (ic.hashn(34) > 0.965), RUST, tone=2, seam="none")


@shape("rope")
def sh_rope(ic, it):
    c0, c1 = it.c(0), it.c(1)
    i = it.id
    if i == "sheet_rope":
        F = D45(16, 16)
        for k, (u0, u1) in enumerate(((-19, -10), (-10, 1), (1, 12), (12, 19))):
            dseg(ic, F, u0, u1, 1.9, c0, mat="cloth", cont=0.8, dt=k % 2)
        for u in (-10, 1, 12):
            ic.ell(*F.pt(u, 0), 3.6, 3.6, c0, mat="cloth", seam="full", cont=1.2)
            ic.fill(ic.m_line(*F.pt(u - 1, -3), *F.pt(u + 1, 3)) & ic.filled, c0, tone=4, seam="none")
            ic.tube([F.pt(u + 1, 2), F.pt(u + 3, 6)], [1.2, 0.9], c0, mat="cloth", seam="full")
            ic.fill(ic.m_line(*F.pt(u - 1, -3), *F.pt(u + 1, 3)) & ic.filled, c1, tone=3, seam="none")
        U, V = F.loc(ic.X, ic.Y)
        ic.fill(ic.filled & ((np.floor(U) % 5) == 0) & (np.abs(V) < 2), c1, tone=2, seam="none")
        return
    if i == "twine":
        ic.ell(15, 16, 10, 10, c0, mat="cloth", cont=0.9)
        for a in (-40, 10, 60):
            G = Fr(15, 16, a)
            ic.fill(ic.m_ell(0, 0, 9.6, 3.2, G) & ~ic.m_ell(0, 0, 8.6, 2.2, G) & ic.filled, c0, tone=3,
                    seam="none")
        ic.poly_line([(23, 21), (27, 25), (25, 29), (29, 30)], c0, tone=2)
        return
    if i in ("wire", "copper_wire") and i == "copper_wire":
        ic.rect(6, 7, 26, 25, c0, mat="metal", sh="cylx")
        ic.fill(ic.m_rect(6, 7, 26, 25) & ((ic.PY % 2) == 0), c0, tone=3, seam="none", keep=True)
        for y in (4.5, 24):
            ic.ell(16, y + 1.5, 12, 3, c1, mat="plastic", seam="full")
        ic.ell(16, 5.5, 3, 1, c1, sh="flat", tone=4, seam="none")
        ic.poly_line([(26, 15), (29, 19), (27, 24), (30, 28)], c0, tone=1)
        return
    # coil (rope or wire)
    thin = i == "wire"
    th = 1.2 if thin else 2.6
    for k in range(3 if thin else 2):
        cx, cy = 15 + k * 1.2, 15 + k * 1.4
        pts = arc_pts(cx, cy, 10.5, 9, 0, 360, 24)
        ic.tube(pts, th, c0 if k % 2 == 0 else c1, mat="metal" if thin else "cloth", seam="full")
    if not thin:
        U = ic.filled
        ic.fill(U & ((ic.PX + ic.PY) % 3 == 0), c0, tone=3, seam="none")
    ic.tube([(24, 21), (27, 25), (25, 29)], [th, th, th * 0.8], c0, mat="metal" if thin else "cloth",
            seam="full")


@shape("duct_tape")
def sh_duct_tape(ic, it):
    c0 = it.c(0)
    ic.poly([(20, 22), (29, 24), (28, 29), (25, 27), (22, 29), (19, 26)], c0, mat="plastic", dt=1)
    m = ic.m_ell(14, 15, 11, 10) | ic.m_ell(17, 18, 11, 10)
    ic.fill(m, c0, "plastic", n=ic.n_sph(15.5, 16.5, 12, 11))
    ic.fill(ic.m_ell(14, 15, 11, 10) & ~ic.m_ell(14, 15, 10, 9), c0, tone=0, seam="none")
    ic.fill(ic.m_ell(14, 15, 5.5, 5), CREAM, tone=3, seam="none")
    ic.cut(ic.m_ell(14, 15, 4.2, 3.8))
    ic.fill(annulus(ic, 14, 15, 7.5, 6.8, ry_out=6.8, ry_in=6.1), c0, tone=3, seam="none")


@shape("glue")
def sh_glue(ic, it):
    c0, c1 = it.c(0, BONE), it.c(1, "#8c4a42")
    _bottle(ic, 16, 7, 29, 6, 2.0, 12, 9, c0, mat="plastic")
    ic.poly([(14, 7), (18, 7), (16.5, 2), (15.5, 2)], c1, mat="plastic", sh="cylx")
    ic.rect(10, 16, 22, 24, c1, mat="paper", seam="full")


# ----------------------------------------------------------------------------
# Item rendering (auto-fit)
# ----------------------------------------------------------------------------
def draw_fallback(ic, it):
    """Unknown icon shape: a twine-tied parcel in the item's colours (readable,
    clearly 'some item', never a blank cell)."""
    c0, c1 = it.c(0, CLOTH), it.c(1, ROPE)
    ic.poly([(5, 12), (16, 7), (27, 12), (27, 24), (16, 29), (5, 24)], c0, mat="paper")
    ic.poly([(5, 12), (16, 7), (27, 12), (16, 17)], c0, tone=1, seam="none")
    ic.poly([(16, 17), (27, 12), (27, 24), (16, 29)], c0, tone=3, seam="none")
    ic.poly_line([(10, 9.5), (21, 14.5), (21, 26.5)], c1, tone=1)
    ic.poly_line([(22, 9.5), (11, 14.5), (11, 26.5)], c1, tone=2)
    ic.ell(16, 12, 2, 1.4, c1, mat="cloth")


# ---- v0.9 Brazilian items: their shapes are drawn in icons_br.py ----
import icons_br  # noqa: E402

icons_br.register(sys.modules[__name__])
# ---- end v0.9 Brazilian items ----


def draw_item(d, S=32):
    """Draw one item icon. Returns (RGBA ndarray, used_fallback, Icon)."""
    it = It(d)
    fn = SHAPES.get(it.shape)
    fallback = fn is None
    fn = fn or draw_fallback
    k = 1.0
    for _ in range(4):
        ic = Icon(S, seed=it.h & 0xFFFF, k=k)
        fn(ic, it)
        img = ic.render()
        w, h = ic.size if hasattr(ic, "size") else (0, 0)
        if w <= S and h <= S:
            break
        k = k * min((S - 2) / (w - 2), (S - 2) / (h - 2)) * 0.995
    return img, fallback, ic


# ============================================================================
# Status / HUD glyphs (24x24, monochrome bone-white + dark outline so the HUD
# can tint them with modulate; bleeding/infected/zombie_infection carry dull red)
# ============================================================================
GLYPH = "#d8d4c8"
GLYPH_RED = "#8c2e26"
STATUS_IDS = [
    "hunger", "thirst", "tired", "exhausted_endurance", "pain", "bleeding", "panic", "stress", "bored",
    "unhappy", "sick", "infected", "hot", "cold", "wet", "injured", "encumbered", "drunk", "hygiene",
    "weight_low", "weight_high", "sleepy", "fracture", "zombie_infection",
    "clock", "sun", "moon", "rain", "snow", "fog", "storm", "thermometer", "power_on", "power_off",
    "water_on", "water_off", "ammo", "weight", "star",
    "hand", "backpack", "heart", "skull", "hammer", "book", "map", "gear", "eye", "ear", "footprint",
    "lock", "key", "door", "window", "fire", "noise", "flashlight", "battery", "car", "fuel",
]
GLYPHS = {}


def glyph(name):
    def deco(fn):
        GLYPHS[name] = fn
        return fn
    return deco


def m_seg(ic, x0, y0, x1, y1, r):
    X, Y = ic.X, ic.Y
    dx, dy = x1 - x0, y1 - y0
    L2 = dx * dx + dy * dy or 1e-9
    t = np.clip(((X - x0) * dx + (Y - y0) * dy) / L2, 0, 1)
    return (X - x0 - t * dx) ** 2 + (Y - y0 - t * dy) ** 2 <= r * r


def m_path(ic, pts, r):
    m = np.zeros(ic.X.shape, bool)
    for a, b in zip(pts, pts[1:]):
        m |= m_seg(ic, a[0], a[1], b[0], b[1], r)
    return m


def gb(ic, m):
    ic.fill(m, GLYPH, tone=2, seam="none")


def gd(ic, m):
    """dark detail (outline colour) inside a glyph."""
    ic.fill(m & ic.filled, OUT, tone=2, seam="none")


def gr(ic, m):
    ic.fill(m, GLYPH_RED, tone=2, seam="none")


def g_finish(ic):
    """2-tone bevel on bone pixels: top/left edge light, bottom/right edge shade."""
    rb = ic._ri.get(rgb_hex(hex_rgb(GLYPH)))
    rr = ic._ri.get(rgb_hex(hex_rgb(GLYPH_RED)))
    for r in (rb, rr):
        if r is None:
            continue
        m = ic.filled & (ic.rid == r)
        hi = m & (~nb(m, 0, -1) | ~nb(m, -1, 0))
        lo = m & (~nb(m, 0, 1) | ~nb(m, 1, 0))
        ic.tone[hi] = 1
        ic.tone[lo & ~hi] = 3
        ic.tone[lo & hi] = 2


def _drop(ic, cx, cy, r):
    return ic.m_ell(cx, cy, r, r) | ic.m_poly([(cx, cy - 2.3 * r), (cx - r * 0.93, cy - 0.35 * r),
                                                (cx + r * 0.93, cy - 0.35 * r)])


def _heart(ic, cx=12, cy=12, s=1.0):
    return (ic.m_ell(cx - 4 * s, cy - 2.5 * s, 4.8 * s, 4.6 * s) | ic.m_ell(cx + 4 * s, cy - 2.5 * s, 4.8 * s, 4.6 * s)
            | ic.m_poly([(cx - 8.6 * s, cy - 1.5 * s), (cx + 8.6 * s, cy - 1.5 * s), (cx, cy + 8.5 * s)]))


def _head(ic, cx=12, cy=9, r=5.5):
    return ic.m_ell(cx, cy, r, r * 1.08) | (ic.m_ell(cx, 23, 9.5, 6.5) & (ic.Y < 22)) | ic.m_rect(cx - 2, cy + 4, cx + 2, 17)


def _cloud(ic, dy=0):
    return (ic.m_ell(7.5, 10 + dy, 4.5, 4) | ic.m_ell(12.5, 7.5 + dy, 5.5, 5) | ic.m_ell(17.5, 10.5 + dy, 4.2, 3.6)
            | ic.m_rect(4, 10 + dy, 21, 14 + dy, r=1.5))


def _thermo(ic, level, cx=10):
    gb(ic, ic.m_rect(cx - 2.5, 2, cx + 2.5, 17, r=2.4) | ic.m_ell(cx, 18.5, 4.2, 4.2))
    gd(ic, ic.m_rect(cx - 0.5, 4, cx + 0.5, 16))
    gb(ic, ic.m_rect(cx - 0.5, level, cx + 0.5, 17))
    gd(ic, ic.m_ell(cx, 18.5, 1.6, 1.6) & ~ic.m_ell(cx, 18.5, 0.9, 0.9) & (ic.Y > 19))


def _slash(ic):
    band = m_seg(ic, 3, 3, 21, 21, 2.2)
    ic.cut(band)
    gb(ic, m_seg(ic, 3.5, 3.5, 20.5, 20.5, 1.0))


def _bolt(ic, ox=0, oy=0, s=1.0):
    pts = [(14, 1), (5, 13), (11, 13), (8, 23), (19, 9), (13, 9), (16, 1)]
    return ic.m_poly([(ox + 12 + (x - 12) * s, oy + 12 + (y - 12) * s) for x, y in pts])


def _faucet(ic):
    gb(ic, ic.m_rect(2, 8, 15, 12, r=1) | ic.m_rect(11, 8, 15, 15, r=1) | ic.m_rect(5, 5, 7, 8) |
       ic.m_rect(2, 4, 10, 6, r=0.8) | ic.m_rect(1, 7, 3, 13))


@glyph("hunger")
def g_hunger(ic):
    for x in (5, 7, 9):
        gb(ic, ic.m_rect(x, 2, x + 1, 8))
    gb(ic, ic.m_rect(5, 7, 10, 10, r=1.2) | ic.m_rect(6.5, 9, 8.5, 22, r=0.8))
    gb(ic, ic.m_poly([(14, 13), (14, 5), (15.5, 2), (18, 2), (18, 13)]) | ic.m_rect(14.5, 12, 17.5, 22, r=1))
    gd(ic, ic.m_rect(14, 12, 18, 13))


@glyph("thirst")
def g_thirst(ic):
    gb(ic, _drop(ic, 12, 15, 6.5))
    gd(ic, m_path(ic, [(8, 14), (8.5, 17), (10, 19)], 0.5))


@glyph("tired")
def g_tired(ic):
    """half-closed eye: heavy lid over the top, iris peeking below."""
    outer = ic.m_ell(12, 12, 10.5, 6.5)
    gb(ic, outer & ~ic.m_ell(12, 12, 8.6, 4.6))
    gb(ic, outer & (ic.Y < 12))
    gb(ic, ic.m_ell(12, 12, 3.6, 3.6) & (ic.Y >= 13))
    gb(ic, ic.m_rect(2, 3, 22, 5, r=1) & ic.m_ell(12, 8, 11, 6))


@glyph("exhausted_endurance")
def g_lungs(ic):
    gb(ic, ic.m_rect(11, 2, 13, 10))
    gb(ic, m_path(ic, [(12, 9), (8, 12)], 0.7) | m_path(ic, [(12, 9), (16, 12)], 0.7))
    gb(ic, ic.m_ell(6.5, 15, 4.5, 7) | ic.m_ell(17.5, 15, 4.5, 7))
    gd(ic, m_path(ic, [(8, 12), (7, 17)], 0.5) | m_path(ic, [(16, 12), (17, 17)], 0.5))


@glyph("pain")
def g_pain(ic):
    pts = []
    for k in range(14):
        a = math.radians(k * (360 / 14) - 90)
        r = 10.5 if k % 2 == 0 else 4.6
        r *= (1.0, 0.85, 1.0, 0.92, 0.8, 1.0, 0.9)[k % 7] if k % 2 == 0 else 1.0
        pts.append((12 + r * math.cos(a), 12 + r * math.sin(a)))
    gb(ic, ic.m_poly(pts))
    gd(ic, ic.m_ell(12, 12, 1.6, 1.6))


@glyph("bleeding")
def g_bleeding(ic):
    gr(ic, _drop(ic, 10, 13, 6))
    gr(ic, _drop(ic, 19, 19, 2.6))
    gb(ic, m_path(ic, [(7, 12), (7.5, 15)], 0.6))


@glyph("panic")
def g_panic(ic):
    gb(ic, _head(ic, 12, 11, 4.6))
    for a, b in (((3, 6), (5.5, 8)), ((21, 6), (18.5, 8)), ((12, 1), (12, 3.5)), ((3, 12), (5.5, 12)),
                 ((21, 12), (18.5, 12))):
        gb(ic, m_seg(ic, a[0], a[1], b[0], b[1], 0.6))


@glyph("stress")
def g_stress(ic):
    gb(ic, _head(ic, 12, 9, 6.5))
    gd(ic, m_path(ic, [(8, 9), (10, 6), (11, 11), (13, 6), (14, 11), (16, 8)], 0.5))


@glyph("bored")
def g_bored(ic):
    gb(ic, ic.m_rect(5, 1, 19, 3.5, r=1) | ic.m_rect(5, 20.5, 19, 23, r=1))
    glass = ic.m_poly([(6.5, 3), (17.5, 3), (13, 12), (17.5, 21), (6.5, 21), (11, 12)])
    gb(ic, glass)
    inner = ic.m_poly([(8.5, 4.5), (15.5, 4.5), (12.5, 11), (15.5, 19.5), (8.5, 19.5), (11.5, 11)])
    gd(ic, inner)
    gb(ic, inner & (ic.Y > 16))
    gb(ic, inner & (ic.Y > 7.5) & (ic.Y < 11))
    gb(ic, ic.m_rect(11.5, 11, 12.5, 16))


@glyph("unhappy")
def g_unhappy(ic):
    gb(ic, _heart(ic, 12, 12))
    gd(ic, m_path(ic, [(12, 6), (10, 9.5), (13.5, 12.5), (10.5, 15.5), (12, 19)], 0.55))


@glyph("sick")
def g_sick(ic):
    gb(ic, _head(ic, 12, 9, 6.5))
    pts = [(12 + 0.42 * a * math.cos(a), 9 + 0.42 * a * math.sin(a)) for a in np.linspace(0.6, 4 * math.pi, 26)]
    gd(ic, m_path(ic, pts, 0.5) & ic.m_ell(12, 9, 5.6, 6))


@glyph("infected")
def g_infected(ic):
    for k in range(8):
        a = math.radians(k * 45 + 22)
        gb(ic, m_seg(ic, 12, 12, 12 + 9 * math.cos(a), 12 + 9 * math.sin(a), 0.8))
        gb(ic, ic.m_ell(12 + 9.5 * math.cos(a), 12 + 9.5 * math.sin(a), 1.6, 1.6))
    gb(ic, ic.m_ell(12, 12, 6.2, 6.2))
    for (x, y) in ((10, 10.5), (14, 11.5), (11.5, 14.5)):
        gr(ic, ic.m_ell(x, y, 1.5, 1.5))


@glyph("hot")
def g_hot(ic):
    _thermo(ic, 4, cx=8)
    for x in (15, 19):
        pts = [(x + 1.2 * math.sin(t), 3 + t * 1.4) for t in np.linspace(0, 10, 12)]
        gb(ic, m_path(ic, pts, 0.6))


@glyph("cold")
def g_cold(ic):
    _thermo(ic, 14, cx=8)
    for a in (0, 60, 120):
        r = math.radians(a)
        gb(ic, m_seg(ic, 17.5 - 4.5 * math.cos(r), 9 - 4.5 * math.sin(r), 17.5 + 4.5 * math.cos(r),
                     9 + 4.5 * math.sin(r), 0.7))


@glyph("wet")
def g_wet(ic):
    gb(ic, _drop(ic, 12, 8, 3.4))
    gb(ic, _drop(ic, 6.5, 18, 3.4))
    gb(ic, _drop(ic, 17.5, 18, 3.4))


@glyph("injured")
def g_injured(ic):
    for ang in (-45, 45):
        F = Fr(12, 12, ang)
        gb(ic, ic.m_rect(-11, -3.2, 11, 3.2, r=3, fr=F))
    gd(ic, ic.m_rect(9, 9, 15, 15) & ~ic.m_rect(10, 10, 14, 14))
    gd(ic, ic.m_px([(11, 11), (13, 12), (11, 13)]))


@glyph("encumbered")
def g_encumbered(ic):
    gb(ic, ic.m_ell(15, 15.5, 7, 7))
    gd(ic, m_path(ic, [(11, 13), (12, 11), (14, 10)], 0.5) & ic.m_ell(15, 15.5, 6, 6))
    for (x, y) in ((3.5, 3.5), (6.5, 6.5)):
        gb(ic, ic.m_ell(x, y, 2.4, 2.4) & ~ic.m_ell(x, y, 1.0, 1.0))
    gb(ic, ic.m_ell(9.3, 9.3, 2.0, 2.0))


@glyph("drunk")
def g_drunk(ic):
    F = Fr(10, 15, -35)
    gb(ic, ic.m_rect(-7, -3.5, 4, 3.5, r=1.5, fr=F) | ic.m_poly([(4, -3.5), (7, -1.5), (7, 1.5), (4, 3.5)], F)
       | ic.m_rect(6.5, -1.3, 11, 1.3, fr=F))
    gd(ic, ic.m_rect(-4, -2, 1, 2, fr=F))
    for (x, y, r) in ((19, 5, 2.3), (15, 2.5, 1.5), (21, 10, 1.4)):
        gb(ic, ic.m_ell(x, y, r, r) & ~ic.m_ell(x, y, r - 1.0, r - 1.0))


@glyph("hygiene")
def g_hygiene(ic):
    F = Fr(9, 16, -12)
    gb(ic, ic.m_rect(-7, -4, 7, 4.5, r=2.5, fr=F))
    gd(ic, ic.m_rect(-4, -1, 4, 1.2, r=1, fr=F) & ~ic.m_rect(-3, -0.3, 3, 0.5, fr=F))
    for (x, y, r) in ((17, 7, 3.2), (21, 3, 1.8), (21.5, 11, 1.6)):
        gb(ic, ic.m_ell(x, y, r, r) & ~ic.m_ell(x, y, r - 1.0, r - 1.0))


def _scale(ic):
    gb(ic, ic.m_rect(2, 7, 16, 22, r=2.5))
    gd(ic, ic.m_ell(9, 12, 4, 2.8) & (ic.Y < 13.5))
    gb(ic, m_seg(ic, 9, 13, 8, 10.5, 0.45))
    gd(ic, ic.m_rect(4, 19, 14, 20))


@glyph("weight_low")
def g_weight_low(ic):
    _scale(ic)
    gb(ic, ic.m_rect(19, 4, 21, 15) | ic.m_poly([(16.5, 14), (23.5, 14), (20, 19.5)]))


@glyph("weight_high")
def g_weight_high(ic):
    _scale(ic)
    gb(ic, ic.m_rect(19, 9, 21, 20) | ic.m_poly([(16.5, 10), (23.5, 10), (20, 4.5)]))


@glyph("sleepy")
def g_sleepy(ic):
    gb(ic, m_path(ic, [(2, 14), (5, 17), (9, 18), (13, 17), (16, 14)], 0.9))
    for x in (4.5, 9, 13.5):
        gb(ic, m_seg(ic, x, 17.5, x - 0.5 + (x - 9) * 0.25, 20.5, 0.5))
    gb(ic, ic.m_rect(14, 2, 21, 4) | ic.m_rect(14, 8, 21, 10) | m_seg(ic, 20, 3.5, 15, 8.5, 0.8))
    gb(ic, ic.m_rect(17, 11, 21, 12.5) | ic.m_rect(17, 14.5, 21, 16) | m_seg(ic, 20.3, 12, 17.7, 15, 0.6))


@glyph("fracture")
def g_fracture(ic):
    def bone_end(x, y):
        return ic.m_ell(x - 1.6, y - 1.6, 2.4, 2.4) | ic.m_ell(x + 1.6, y + 1.6, 2.4, 2.4)
    left = m_seg(ic, 4, 20, 11, 13, 1.8) | bone_end(3.5, 20.5)
    right = m_seg(ic, 13, 11, 20, 4, 1.8) | bone_end(20.5, 3.5)
    gb(ic, left | right)
    ic.cut(m_path(ic, [(9, 12), (11, 13), (11.5, 11.5), (13.5, 12.5), (15, 14)], 0.75))


@glyph("zombie_infection")
def g_zombie(ic):
    gb(ic, ic.m_ell(12, 12, 10.5, 9.5))
    for lo, hi, ry in ((200, 340, -1), (20, 160, 1)):
        for a in np.linspace(lo, hi, 5):
            r = math.radians(a)
            x, y = 12 + 6.8 * math.cos(r), 12 + 4.8 * math.sin(r)
            gr(ic, ic.m_ell(x, y, 1.15, 1.6, Fr(x, y, a - 90)) if False else ic.m_rect(x - 1, y - 1, x + 1, y + 1.2))
    gr(ic, _drop(ic, 17, 20.5, 1.6))


@glyph("clock")
def g_clock(ic):
    gb(ic, ic.m_ell(12, 12, 10, 10))
    for a in range(0, 360, 90):
        x, y = 12 + 7.5 * math.cos(math.radians(a)), 12 + 7.5 * math.sin(math.radians(a))
        gd(ic, ic.m_px([(x, y)]))
    gd(ic, ic.m_rect(11.5, 5.5, 12.5, 12.5) | ic.m_rect(12, 11.5, 16.5, 12.5))


@glyph("sun")
def g_sun(ic):
    gb(ic, ic.m_ell(12, 12, 5.2, 5.2))
    for k in range(8):
        a = math.radians(k * 45)
        gb(ic, m_seg(ic, 12 + 7.5 * math.cos(a), 12 + 7.5 * math.sin(a), 12 + 10.5 * math.cos(a),
                     12 + 10.5 * math.sin(a), 0.85))


@glyph("moon")
def g_moon(ic):
    gb(ic, ic.m_ell(12, 12, 9.5, 9.5) & ~ic.m_ell(16.5, 9, 8, 8))
    gd(ic, ic.m_px([(6, 14), (8, 18)]))


@glyph("rain")
def g_rain(ic):
    gb(ic, _cloud(ic, -1))
    for x in (7, 12, 17):
        gb(ic, m_seg(ic, x, 16, x - 2, 21, 0.75))


@glyph("snow")
def g_snow(ic):
    for a in (90, 30, 150):
        r = math.radians(a)
        dx, dy = 10 * math.cos(r), 10 * math.sin(r)
        gb(ic, m_seg(ic, 12 - dx, 12 - dy, 12 + dx, 12 + dy, 0.8))
        for sgn in (1, -1):
            ex, ey = 12 + sgn * dx * 0.72, 12 + sgn * dy * 0.72
            for off in (40, -40):
                rr = math.radians(a + (0 if sgn > 0 else 180) + off)
                gb(ic, m_seg(ic, ex, ey, ex + 2.8 * math.cos(rr), ey + 2.8 * math.sin(rr), 0.55))


@glyph("fog")
def g_fog(ic):
    for k, (x0, x1) in enumerate(((3, 19), (6, 22), (2, 17), (7, 21))):
        y = 4.5 + k * 5
        pts = [(x, y + 0.9 * math.sin(x * 0.7)) for x in np.linspace(x0, x1, 10)]
        gb(ic, m_path(ic, pts, 1.0))


@glyph("storm")
def g_storm(ic):
    gb(ic, _cloud(ic, -2))
    ic.cut(ic.m_poly([(12, 9), (7, 17), (11, 17), (9, 24), (17, 13), (13, 13), (15, 9)]) & ~_cloud(ic, -2) |
           (dil4(ic.m_poly([(12.5, 12), (8, 17.5), (11.5, 17.5), (10, 23), (16, 14), (12.5, 14)])) & _cloud(ic, -2)))
    gb(ic, ic.m_poly([(12.5, 12), (8, 17.5), (11.5, 17.5), (10, 23), (16, 14), (12.5, 14)]))


@glyph("thermometer")
def g_thermometer(ic):
    _thermo(ic, 9, cx=10)
    for y in (4, 8, 12):
        gb(ic, ic.m_rect(14, y, 17 if y != 8 else 18, y + 1))


@glyph("power_on")
def g_power_on(ic):
    gb(ic, _bolt(ic))


@glyph("power_off")
def g_power_off(ic):
    gb(ic, _bolt(ic))
    _slash(ic)


@glyph("water_on")
def g_water_on(ic):
    _faucet(ic)
    gb(ic, _drop(ic, 13, 20, 2.6))


@glyph("water_off")
def g_water_off(ic):
    _faucet(ic)
    gb(ic, ic.m_rect(11, 17, 15, 19))
    _slash(ic)


@glyph("ammo")
def g_ammo(ic):
    for x in (4, 10.5, 17):
        gb(ic, ic.m_rect(x - 1.5, 11, x + 2.5, 22, r=0.6) | ic.m_ell(x + 0.5, 10.5, 2.0, 5.5) & (ic.Y < 11))
        gd(ic, ic.m_rect(x - 1.5, 11, x + 2.5, 12) | ic.m_rect(x - 1.5, 19, x + 2.5, 20))


@glyph("weight")
def g_weight(ic):
    gb(ic, (ic.m_ell(12, 7, 6, 5) & ~ic.m_ell(12, 7.5, 3.4, 2.6)) & (ic.Y < 10))
    gb(ic, ic.m_ell(12, 15, 9, 7.5) & (ic.Y < 21.5))
    gd(ic, ic.m_rect(7, 14, 17, 15) & ic.m_ell(12, 15, 7, 6))


@glyph("star")
def g_star(ic):
    pts = []
    for k in range(10):
        a = math.radians(-90 + k * 36)
        r = 10.5 if k % 2 == 0 else 4.4
        pts.append((12 + r * math.cos(a), 12.6 + r * math.sin(a)))
    gb(ic, ic.m_poly(pts))


@glyph("hand")
def g_hand(ic):
    for (x, top) in ((6.5, 4), (9.5, 2), (12.5, 2.5), (15.5, 5)):
        gb(ic, ic.m_rect(x, top, x + 2.4, 13, r=1.1))
    gb(ic, ic.m_rect(6.5, 10, 18, 21, r=2.5))
    gb(ic, m_seg(ic, 17, 16, 21, 9.5, 1.5))


@glyph("backpack")
def g_backpack(ic):
    gb(ic, ic.m_ell(12, 3.5, 3, 2.5) & ~ic.m_ell(12, 3.5, 1.4, 1.0) & (ic.Y < 4))
    gb(ic, ic.m_rect(4, 4, 20, 22, r=4))
    gd(ic, ic.m_rect(6.5, 12, 17.5, 20, r=1.5) & ~ic.m_rect(7.5, 13, 16.5, 19))
    gd(ic, ic.m_rect(6, 9, 18, 10))


@glyph("heart")
def g_heart(ic):
    gb(ic, _heart(ic, 12, 12))
    gd(ic, ic.m_px([(7, 9), (6, 10)]))


@glyph("skull")
def g_skull(ic):
    gb(ic, ic.m_ell(12, 10, 9, 8.5) | ic.m_rect(7, 14, 17, 21, r=1.5))
    gd(ic, ic.m_ell(8.5, 11, 2.4, 2.6) | ic.m_ell(15.5, 11, 2.4, 2.6))
    gd(ic, ic.m_poly([(12, 13.5), (10.5, 16), (13.5, 16)]))
    for x in (9, 11, 13, 15):
        gd(ic, ic.m_rect(x, 18, x + 1, 21))


@glyph("hammer")
def g_hammer(ic):
    gb(ic, m_seg(ic, 4, 21, 13, 12, 1.5))
    F = Fr(15, 9, -45)
    gb(ic, ic.m_rect(-3, -8, 3.5, 4, fr=F, r=0.8))
    gb(ic, ic.m_poly([(-3, 4), (3.5, 4), (1.5, 8), (-1, 8)], F))


@glyph("book")
def g_book(ic):
    gb(ic, ic.m_poly([(1, 5), (6, 4), (11.5, 6), (11.5, 21), (6, 19.5), (1, 20.5)]))
    gb(ic, ic.m_poly([(23, 5), (18, 4), (12.5, 6), (12.5, 21), (18, 19.5), (23, 20.5)]))
    for y in (9, 12, 15):
        gd(ic, ic.m_rect(3.5, y, 9.5, y + 1) | ic.m_rect(14.5, y, 20.5, y + 1))


@glyph("map")
def g_map(ic):
    gb(ic, ic.m_poly([(1, 5), (8, 3), (16, 5), (23, 3), (23, 19), (16, 21), (8, 19), (1, 21)]))
    gd(ic, ic.m_line(8, 4, 8, 18) | ic.m_line(16, 6, 16, 20))
    for k, (x, y) in enumerate(((3, 17), (5, 15), (7, 13), (10, 12), (12, 13))):
        gd(ic, ic.m_px([(x, y)]))
    gd(ic, m_seg(ic, 15, 8, 19, 12, 0.45) | m_seg(ic, 19, 8, 15, 12, 0.45))


@glyph("gear")
def g_gear(ic):
    gb(ic, ic.m_ell(12, 12, 7.5, 7.5))
    for k in range(8):
        F = Fr(12, 12, k * 45)
        gb(ic, ic.m_rect(6, -2, 10.5, 2, fr=F))
    ic.cut(ic.m_ell(12, 12, 2.8, 2.8))


@glyph("eye")
def g_eye(ic):
    eye = ic.m_ell(12, 12, 10.5, 6)
    gb(ic, eye)
    gd(ic, ic.m_ell(12, 12, 4, 4) & eye)
    gb(ic, ic.m_ell(12, 12, 1.6, 1.6))
    gb(ic, ic.m_px([(10, 10)]))


@glyph("ear")
def g_ear(ic):
    gb(ic, ic.m_ell(12, 11, 7, 9.5) & ~ic.m_ell(15, 12, 4.5, 6.5) | ic.m_ell(11, 18, 4, 4))
    ic.cut(ic.m_rect(14, 16, 24, 24))
    gd(ic, m_path(ic, [(10, 8), (12, 6.5), (14.5, 8), (13, 11), (11, 12)], 0.5))


@glyph("footprint")
def g_footprint(ic):
    for (cx, cy, a) in ((7.5, 13.5, -12), (16.5, 9.5, 12)):
        F = Fr(cx, cy, a)
        gb(ic, ic.m_ell(0, -2.5, 3.4, 5.0, F))
        gb(ic, ic.m_ell(0, 6.0, 2.6, 2.7, F))
        gd(ic, ic.m_rect(-3, -3, 3, -2, fr=F) & ic.m_ell(0, -2.5, 2.6, 4.2, F))


@glyph("lock")
def g_lock(ic):
    gb(ic, (ic.m_ell(12, 8.5, 6, 6.5) & ~ic.m_ell(12, 8.5, 3.6, 4.2)) & (ic.Y < 11))
    gb(ic, ic.m_rect(4, 10, 20, 22, r=1.6))
    gd(ic, ic.m_ell(12, 14.5, 1.6, 1.6) | ic.m_rect(11.5, 15, 12.5, 19))


@glyph("key")
def g_key(ic):
    gb(ic, ic.m_ell(6.5, 12, 5, 5) & ~ic.m_ell(6.5, 12, 2.2, 2.2))
    gb(ic, ic.m_rect(10, 10.5, 22, 13.5) | ic.m_rect(17, 13, 19, 17) | ic.m_rect(20.5, 13, 22.5, 16))


@glyph("door")
def g_door(ic):
    gb(ic, ic.m_rect(5, 1, 19, 23, r=0.6))
    gd(ic, (ic.m_rect(7.5, 3.5, 16.5, 10) & ~ic.m_rect(8.5, 4.5, 15.5, 9)) |
       (ic.m_rect(7.5, 12, 16.5, 20.5) & ~ic.m_rect(8.5, 13, 15.5, 19.5)))
    gd(ic, ic.m_rect(15, 11, 17, 12))


@glyph("window")
def g_window(ic):
    gb(ic, ic.m_rect(3, 2, 21, 22))
    for (a, b, c, d) in ((5, 4, 11, 11), (13, 4, 19, 11), (5, 13, 11, 20), (13, 13, 19, 20)):
        gd(ic, ic.m_rect(a, b, c, d))
        gb(ic, ic.m_px([(a + 1, b + 1)]))
    gb(ic, ic.m_rect(2, 21, 22, 23))


@glyph("fire")
def g_fire(ic):
    outer = ic.m_poly([(12, 1), (15, 6), (18, 4), (20, 11), (19, 17), (15, 22), (9, 22), (5, 18), (4, 12),
                       (7, 7), (9, 10)])
    gb(ic, outer)
    gd(ic, ic.m_poly([(12, 10), (14.5, 14), (14.5, 18), (12, 20), (9.5, 18), (10, 14)]))
    gb(ic, ic.m_ell(12, 18, 1.6, 1.6))


@glyph("noise")
def g_noise(ic):
    gb(ic, ic.m_rect(2, 9, 6, 15) | ic.m_poly([(5, 9), (11, 4), (11, 20), (5, 15)]))
    for r in (4.5, 8.5):
        gb(ic, (ic.m_ell(11, 12, r + 1.2, r + 1.2) & ~ic.m_ell(11, 12, r, r)) & (ic.X > 13) &
           (np.abs(ic.Y - 12) < (ic.X - 11) * 1.3))


@glyph("flashlight")
def g_flashlight(ic):
    gb(ic, m_seg(ic, 3, 21, 11, 13, 2.4))
    F = Fr(13, 11, -45)
    gb(ic, ic.m_poly([(-3, -2.4), (2, -4), (2, 4), (-3, 2.4)], F))
    for a in (-25, 0, 25):
        r = math.radians(-45 + a)
        gb(ic, m_seg(ic, 16 + 3 * math.cos(r), 8 + 3 * math.sin(r), 16 + 8 * math.cos(r), 8 + 8 * math.sin(r),
                     0.6))
    gd(ic, ic.m_px([(7, 16)]))


@glyph("battery")
def g_battery(ic):
    gb(ic, ic.m_rect(2, 6, 20, 18, r=1.2) | ic.m_rect(20, 9, 23, 15))
    gd(ic, ic.m_rect(4, 8, 18, 16))
    for x in (5, 9, 13):
        gb(ic, ic.m_rect(x, 9, x + 3, 15))


@glyph("car")
def g_car(ic):
    gb(ic, ic.m_rect(1, 11, 23, 18, r=2) | ic.m_poly([(5, 11.5), (8, 5), (16, 5), (20, 11.5)]))
    gd(ic, ic.m_poly([(7.5, 10.5), (9, 6.5), (11.5, 6.5), (11.5, 10.5)]) |
       ic.m_poly([(13, 10.5), (13, 6.5), (15.5, 6.5), (18, 10.5)]))
    for x in (6, 18):
        ic.cut(ic.m_ell(x, 18, 4, 4))
        gb(ic, ic.m_ell(x, 18.5, 3.2, 3.2))
        gd(ic, ic.m_ell(x, 18.5, 1.2, 1.2))


@glyph("fuel")
def g_fuel(ic):
    gb(ic, ic.m_rect(3, 3, 14, 22, r=1.2) | ic.m_rect(2, 20, 15, 23))
    gd(ic, ic.m_rect(5, 5, 12, 10))
    gb(ic, m_path(ic, [(14, 8), (18, 8), (19, 18), (21, 18), (21, 10)], 0.75))
    gb(ic, ic.m_rect(19.5, 5, 22.5, 10, r=0.6))


def draw_status(name, S=24):
    """Draw one HUD glyph (auto-fitted into S x S incl. outline)."""
    k = 1.0
    for _ in range(4):
        ic = Icon(S, seed=zlib.crc32(name.encode()) & 0xFFFF, k=k)
        GLYPHS[name](ic)
        g_finish(ic)
        img = ic.render()
        w, h = ic.size
        if w <= S and h <= S:
            break
        k = k * min((S - 2) / (w - 2), (S - 2) / (h - 2)) * 0.995
    return img, ic


# ============================================================================
# Application icon (64x64 pixel art, exported 4x = 256, + multi-size .ico)
# ============================================================================
BAYER4 = (np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) + 0.5) / 16.0


def draw_app_icon(N=64):
    """Lone survivor on rubble against a ruined skyline and a dull red sky."""
    ys, xs = np.mgrid[0:N, 0:N]
    img = np.zeros((N, N, 3), float)
    sky = [hex_rgb(c) for c in ("#120d0c", "#221210", "#3a1813", "#5a2118", "#7a2e1e", "#94432a")]
    t = np.clip(ys / 46.0, 0, 1) * (len(sky) - 1)
    t = t + (BAYER4[ys % 4, xs % 4] - 0.5) * 0.9
    idx = np.clip(np.floor(t + 0.5).astype(int), 0, len(sky) - 1)
    pal = np.array(sky, float)
    img[:] = pal[idx]
    # low sun disc behind the skyline
    d = np.sqrt((xs - 41.5) ** 2 + (ys - 41.5) ** 2)
    sun = d <= 13 + (BAYER4[ys % 4, xs % 4] - 0.5) * 1.6
    img[sun] = hex_rgb("#a8503a")
    img[(d <= 10.5) & sun] = hex_rgb("#b8623f")
    img[(d <= 7.5) & sun & (ys < 40)] = hex_rgb("#c27348")
    rng = random.Random(1987)
    # far skyline (haze)
    far = np.zeros((N, N), bool)
    x = 0
    while x < N:
        w = rng.randint(4, 8)
        h = rng.randint(14, 24)
        top = 48 - h
        far[top:, x:x + w] = True
        if rng.random() < 0.5:  # broken roof notch
            nx = x + rng.randint(0, max(0, w - 2))
            far[top:top + rng.randint(2, 4), nx:nx + 2] = False
        x += w
    img[far] = img[far] * 0.35 + np.array(hex_rgb("#2c1512")) * 0.65
    # near skyline
    near = np.zeros((N, N), bool)
    x = -2
    while x < N:
        w = rng.randint(6, 12)
        h = rng.randint(8, 19)
        top = 52 - h
        near[top:, max(0, x):x + w] = True
        for k in range(rng.randint(1, 3)):  # jagged broken tops
            jx = x + rng.randint(0, max(1, w - 3))
            jd = rng.randint(2, 5)
            for q in range(jd):
                near[top + q, max(0, jx + q):max(0, jx + q + 2)] = False
        x += w + rng.randint(0, 2)
    # leaning crane / antenna
    for k in range(18):
        cx, cy = 52 - k * 0.35, 33 - k
        near[int(cy), int(cx)] = True
        near[int(cy), int(cx) + 1] = True
    for k in range(10):
        near[16, 46 + k] = True
    near[17:21, 54] = True
    img[near] = hex_rgb("#140e0d")
    # dim windows in the near buildings
    win = near & ((xs % 4) == 1) & ((ys % 5) == 2) & (ys > 38)
    lit = win & (np.array([[((x * 73 + y * 151) % 17) == 0 for x in range(N)] for y in range(N)]))
    img[win & ~lit] = hex_rgb("#1e1512")
    img[lit] = hex_rgb("#6a3a22")
    # ground / rubble
    ground = ys >= 52
    bumps = np.zeros((N, N), bool)
    for k in range(14):
        bx, by, br = rng.randint(0, N), rng.randint(49, 54), rng.uniform(1.5, 3.5)
        bumps |= ((xs - bx) ** 2 + ((ys - by) * 1.6) ** 2) <= br * br
    img[ground | bumps] = hex_rgb("#0d0a09")
    # survivor silhouette (backlit, rim light on the sun side)
    fig = np.zeros((N, N), bool)

    def disc(cx, cy, r):
        return (xs - cx) ** 2 + (ys - cy) ** 2 <= r * r

    def bar(x0, y0, x1, y1, r):
        dx, dy = x1 - x0, y1 - y0
        L2 = dx * dx + dy * dy
        tt = np.clip(((xs - x0) * dx + (ys - y0) * dy) / L2, 0, 1)
        return (xs - x0 - tt * dx) ** 2 + (ys - y0 - tt * dy) ** 2 <= r * r
    fig |= disc(22, 30.5, 2.6)                      # head
    fig |= bar(21.5, 34, 22.5, 43, 2.7)             # torso
    fig |= bar(18.5, 34, 19, 41, 2.4)               # backpack
    fig |= bar(21, 43, 19.5, 53, 1.5)               # legs
    fig |= bar(23.5, 43, 25.5, 53, 1.5)
    fig |= bar(23.5, 35, 26, 42, 1.1)               # arm
    fig |= bar(26, 42, 31, 52.5, 0.9)               # bat / pipe held low
    fig |= bar(30, 50.5, 31.5, 53.5, 1.3)
    fig |= bar(20, 28.5, 24.5, 28.5, 1.0)           # hood/cap brim
    img[fig] = hex_rgb("#0a0807")
    rim = fig & ~np.roll(fig, -1, axis=1) & (ys < 53)
    img[rim] = hex_rgb("#6e3324")
    # ash particles
    for k in range(18):
        ax, ay = rng.randint(2, N - 3), rng.randint(3, 40)
        img[ay, ax] = np.array(hex_rgb("#8a6a5a")) * rng.uniform(0.6, 1.0)
    # rounded dark frame, transparent corners
    a = np.full((N, N), 255, np.uint8)
    cr = 7
    corner_out = np.zeros((N, N), bool)
    for (cx, cy) in ((cr, cr), (N - 1 - cr, cr), (cr, N - 1 - cr), (N - 1 - cr, N - 1 - cr)):
        qx = (xs <= cr) if cx == cr else (xs >= N - 1 - cr)
        qy = (ys <= cr) if cy == cr else (ys >= N - 1 - cr)
        corner_out |= qx & qy & (((xs - cx) ** 2 + (ys - cy) ** 2) > (cr + 0.5) ** 2)
    inside = ~corner_out
    border = inside & ~(np.roll(inside, 1, 0) & np.roll(inside, -1, 0) & np.roll(inside, 1, 1) &
                        np.roll(inside, -1, 1))
    border |= inside & ((xs == 0) | (ys == 0) | (xs == N - 1) | (ys == N - 1))
    border2 = inside & ~border & ~(np.roll(inside & ~border, 1, 0) & np.roll(inside & ~border, -1, 0) &
                                   np.roll(inside & ~border, 1, 1) & np.roll(inside & ~border, -1, 1))
    img[border] = OUTLINE
    img[border2] = hex_rgb("#3a2a24")
    a[corner_out] = 0
    out = np.zeros((N, N, 4), np.uint8)
    out[..., :3] = np.clip(img, 0, 255).astype(np.uint8)
    out[..., 3] = a
    return Image.fromarray(out, "RGBA")


# ============================================================================
# Driver
# ============================================================================
def load_items():
    items, seen = [], set()
    for path in DATA_ITEMS:
        if not path.exists():
            continue
        for d in json.loads(path.read_text(encoding="utf-8")).get("items", []):
            if d.get("id") and d["id"] not in seen:
                seen.add(d["id"])
                items.append(d)
    return items


def build_atlas(frames, S, columns=COLUMNS):
    rows = max(1, math.ceil(len(frames) / columns))
    atlas = Image.new("RGBA", (columns * S, rows * S), (0, 0, 0, 0))
    for k, arr in enumerate(frames):
        atlas.paste(Image.fromarray(arr, "RGBA"), ((k % columns) * S, (k // columns) * S))
    return atlas


def write_json(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def make_preview(items, item_frames, status_frames, app_img, path):
    font = ImageFont.load_default(size=10)
    big = ImageFont.load_default(size=14)
    cols, sc = 14, 2
    cw, ch = 32 * sc + 12, 32 * sc + 16
    n = len(items)
    rows = math.ceil(n / cols)
    scols = 15
    sw, sh = 24 * 3 + 14, 24 * 3 + 16
    srows = math.ceil(len(STATUS_IDS) / scols)
    W = max(cols * cw, scols * sw) + 20
    H = 30 + rows * ch + 40 + srows * sh + 40 + 256 + 20
    page = Image.new("RGBA", (W, H), (44, 41, 38, 255))
    dr = ImageDraw.Draw(page)
    dr.text((10, 8), "DEAD CITY - item icons (%d, 2x)  |  gen_icons.py" % n, fill=(216, 212, 200, 255), font=big)
    for k, (d, arr) in enumerate(zip(items, item_frames)):
        x, y = 10 + (k % cols) * cw, 30 + (k // cols) * ch
        dr.rectangle([x, y, x + 32 * sc + 3, y + 32 * sc + 3], fill=(33, 31, 29, 255))
        page.alpha_composite(Image.fromarray(arr, "RGBA").resize((32 * sc, 32 * sc), Image.NEAREST), (x + 2, y + 2))
        dr.text((x, y + 32 * sc + 4), d["id"][:13], fill=(196, 190, 176, 255), font=font)
    y0 = 30 + rows * ch + 14
    dr.text((10, y0), "status / HUD glyphs (24x24, 3x)", fill=(216, 212, 200, 255), font=big)
    for k, (name, arr) in enumerate(zip(STATUS_IDS, status_frames)):
        x, y = 10 + (k % scols) * sw, y0 + 22 + (k // scols) * sh
        page.alpha_composite(Image.fromarray(arr, "RGBA").resize((72, 72), Image.NEAREST), (x, y))
        dr.text((x, y + 73), name[:14], fill=(196, 190, 176, 255), font=font)
    y1 = y0 + 22 + srows * sh + 10
    dr.text((10, y1), "application icon (256 + 64 + 32 + 16)", fill=(216, 212, 200, 255), font=big)
    page.alpha_composite(app_img.resize((256, 256), Image.NEAREST), (10, y1 + 22))
    for k, s in enumerate((64, 32, 16)):
        page.alpha_composite(app_img.resize((s, s), Image.LANCZOS if s < 64 else Image.NEAREST),
                             (290 + k * 80, y1 + 22))
    path.parent.mkdir(parents=True, exist_ok=True)
    page.convert("RGB").save(path)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--no-preview", action="store_true")
    args = ap.parse_args(argv)

    # ---- items
    items = load_items()
    frames, fallback_ids, small = [], [], []
    meta = {"frame_size": [32, 32], "columns": COLUMNS, "frames": {}}
    for k, d in enumerate(items):
        arr, fb, ic = draw_item(d)
        frames.append(arr)
        meta["frames"][d["id"]] = k
        if fb:
            fallback_ids.append((d["id"], (d.get("icon") or {}).get("shape", "")))
        if max(ic.size) < 20:
            small.append((d["id"], ic.size))
        if ic.warn:
            print("  warn", d["id"], ic.warn)
    # generic parcel frame for ids added later without an icon (documented "fallback" index)
    fb_arr, _, _ = draw_item({"id": "__fallback__", "category": "misc", "icon": {"shape": "", "colors": []}})
    frames.append(fb_arr)
    meta["fallback"] = len(frames) - 1
    for path in (OUT_ITEMS_PNG, OUT_STATUS_PNG, OUT_APP_PNG):
        path.parent.mkdir(parents=True, exist_ok=True)
    build_atlas(frames, 32).save(OUT_ITEMS_PNG)
    write_json(OUT_ITEMS_JSON, meta)
    print("items: %d icons (+1 fallback frame) -> %s" % (len(items), OUT_ITEMS_PNG.relative_to(ROOT)))
    if fallback_ids:
        print("  FALLBACK (unknown icon.shape):", fallback_ids)
    if small:
        print("  small icons (<20px):", small)

    # ---- status glyphs
    sframes = []
    smeta = {"frame_size": [24, 24], "columns": COLUMNS, "frames": {}}
    for k, name in enumerate(STATUS_IDS):
        arr, ic = draw_status(name)
        sframes.append(arr)
        smeta["frames"][name] = k
        if ic.warn:
            print("  warn", name, ic.warn)
    OUT_STATUS_PNG.parent.mkdir(parents=True, exist_ok=True)
    build_atlas(sframes, 24).save(OUT_STATUS_PNG)
    write_json(OUT_STATUS_JSON, smeta)
    print("status: %d glyphs -> %s" % (len(STATUS_IDS), OUT_STATUS_PNG.relative_to(ROOT)))

    # ---- app icon
    app = draw_app_icon(64)
    app256 = app.resize((256, 256), Image.NEAREST)
    app256.save(OUT_APP_PNG)
    sizes = {256: app256, 128: app.resize((128, 128), Image.NEAREST), 64: app,
             48: app256.resize((48, 48), Image.LANCZOS), 32: app.reduce(2), 16: app.reduce(4)}
    sizes[256].save(OUT_APP_ICO, format="ICO", sizes=[(s, s) for s in sorted(sizes)],
                    append_images=[sizes[s] for s in sorted(sizes) if s != 256])
    print("app icon -> %s, %s" % (OUT_APP_PNG.relative_to(ROOT), OUT_APP_ICO.relative_to(ROOT)))

    # ---- preview (QA evidence)
    if not args.no_preview:
        make_preview(items, frames[:len(items)], sframes, app, OUT_PREVIEW)
        print("preview -> %s" % OUT_PREVIEW.relative_to(ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
