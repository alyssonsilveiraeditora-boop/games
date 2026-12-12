"""DEAD CITY - Carnaval costume overlays (v0.9.0) for gen_characters.py.

The outbreak began at Carnaval, so many of the dead still wear their
costumes. These overlays follow the user's reference sheets
(br_refs A_carnival_zombies / B_carnival_zombies): the passistas' feather
headdresses (esplendor), the red feather crest and the feathered back piece
(costeiro), Rei Momo's crown and cape, the pirate's tricorn, the malandro's
panama, the clown's wig, ruff and face paint, the carnival eye mask, an eye
patch and the flower lei (colar havaiano).

They use the same encoding and helpers as char_overlays (spheres in the
head / torso frame, sub-parts 0..6 coloured by the game). Sub-parts:
  esplendor / penacho / costeiro: 0 back plumes, 4 and 5 alternate back
    plumes, 1 front plumes, 6 alternate front plumes, 2 band and cap,
    3 gems.
  coroa: 0 gold, 1 velvet cap, 3 gems.   capa: 0 cloth, 1 trim.
  tricornio: 0 felt, 1 trim, 2 skull emblem.   panama: 0 straw, 1 band.
  peruca: 0 hair puffs, 1 bald cap.   maquiagem: 0 base, 1 nose, 2 eyes,
  3 mouth.   mascara: 0 mask, 1 trim, 2 eye holes, 3 gems.
  colar_havaiano: 0, 1, 4, 5 flowers, 2 leaves.   gola: 0 ruff, 1 edge.

Plumes reach above the head and past the 48 x 78 stand frame, so the tall
ones are marked "overhang": gen_characters renders them on a frame grown
by OVERHANG and stores frame offsets that may be negative (the game places
every layer by its own offset, so nothing else changes).
"""
from __future__ import annotations

import math

import numpy as np

import char_overlays as OV

B_HEAD, B_TORSO = OV.B_HEAD, OV.B_TORSO

# Logical px a frame grows by for "overhang" overlays: left, right, top, bottom.
OVERHANG = (16, 16, 20, 8)


def carn(name, kind="head", frame="head", strands=False, thr=0.72, post=None, overhang=False):
    """Registers a carnival overlay (OV.overlay plus the overhang flag)."""
    def deco(fn):
        OV.overlay(name, kind, frame, strands, thr, post)(fn)
        OV.SPECS[name]["overhang"] = overhang
        return fn
    return deco


def _n(v):
    v = np.asarray(v, dtype=float)
    n = float(np.linalg.norm(v))
    return v / n if n > 1e-9 else v


def _path_spheres(pr, pts, radii, sub, bone, step=0.009):
    """Spheres along a polyline [param pts] (world) whose radius follows
    [param radii] (one per point), at most [param step] apart."""
    for (a, ra), (b, rb) in zip(zip(pts[:-1], radii[:-1]), zip(pts[1:], radii[1:])):
        n = max(2, int(math.ceil(np.linalg.norm(b - a) / step)) + 1)
        for t in np.linspace(0.0, 1.0, n):
            pr.sphere(a + (b - a) * t, ra + (rb - ra) * t, sub, bone, 1, 0)


def _feather_radii(n, width, tip=0.008, base=0.01):
    """Radius profile of a plume sampled at n points: thin at the quill,
    widest at 60 % of its length, tapering to a round tip."""
    out = []
    for i in range(n):
        t = i / max(1, n - 1)
        bulge = math.sin(math.pi * min(1.0, t / 1.18)) ** 0.75
        out.append(max(tip if t > 0.5 else base, width * bulge))
    return out


def plume(pr, F, bone, base, direction, length, width, sub, curl=None, n=7):
    """A feather in frame [param F] (local coordinates): from [param base]
    along [param direction] for [param length] metres; [param curl] is a
    local vector added along it with t^2 (a gentle bend)."""
    d = _n(direction)
    pts = []
    for i in range(n):
        t = i / (n - 1)
        p = np.asarray(base, dtype=float) + d * length * t
        if curl is not None:
            p = p + np.asarray(curl, dtype=float) * t * t
        pts.append(F.pt(p))
    _path_spheres(pr, pts, _feather_radii(n, width), sub, bone)


def _hband(pr, P, R, u_front, u_back, rad, sub, n=30, fx=-0.008):
    """A band around the head (head-local), higher at the front."""
    for i in range(n):
        a = 2.0 * math.pi * i / n
        fr = 0.5 + 0.5 * math.cos(a)
        OV.hsph(pr, P, (fx + R * math.cos(a), R * math.sin(a), u_back + (u_front - u_back) * fr), rad, sub)


C_TOP = OV.clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [0.0, 0.05]))


def _crown_cap(pr, P, sub=2):
    """Fabric cap over the top of the head, inside the band."""
    OV.shell(pr, P, 0.094, C_TOP, sub)


# ---------------------------------------------------------------- esplendor
# The passistas' plumes. "esplendor" is the crest of A_carnival_zombies 1-2
# and B 1: long plumes sweep up and back from a jewelled band (back colours
# 0 / 4 / 5), shorter ones stand at the front (1 / 6). "esplendor_leque" is
# the big fan of A 3 and B 2: plumes all around the head like a halo, down
# to the shoulders, over a crown band with points.
def _dir(beta, psi, lean=0.0):
    """Head-local direction tilted [param beta] degrees from straight up
    towards azimuth [param psi] (0 = back, +-90 = the sides)."""
    b, p = math.radians(beta), math.radians(psi)
    return (-math.sin(b) * math.cos(p) + lean, math.sin(b) * math.sin(p), math.cos(b))


def _crest(pr, P, length=0.44):
    hc = P.hc
    back = [(8, 0), (24, -38), (24, 38), (42, 0), (44, -68), (44, 68), (60, -32), (60, 32), (76, 0),
            (70, -78), (70, 78)]
    for i, (beta, psi) in enumerate(back):
        d = _dir(beta, psi)
        base = (-0.025 - 0.02 * math.sin(math.radians(beta)), 0.035 * math.sin(math.radians(psi)), 0.085)
        plume(pr, hc, B_HEAD, base, d, length, 0.06, (0, 4, 5)[i % 3], curl=(-0.03, 0.0, -0.06 * beta / 90.0))
    front = [(-12, 0), (6, -42), (6, 42), (24, -88), (24, 88)]
    for i, (beta, psi) in enumerate(front):
        d = _dir(beta, psi, lean=0.12)
        base = (0.035, 0.03 * math.sin(math.radians(psi)), 0.09)
        plume(pr, hc, B_HEAD, base, d, length * 0.68, 0.05, (1, 6)[i % 2], curl=(-0.05, 0.0, 0.0))
    start = np.array((-0.085, 0.0, 0.03))    # one plume hanging down the back
    end = np.asarray(OV.hang(P, start, 0.26, back=0.35))
    plume(pr, hc, B_HEAD, start, end - start, 0.26, 0.04, 6, n=5)


def _halo(pr, P, length=0.46, n_back=15, spread=128.0):
    hc = P.hc
    for i in range(n_back):
        th = math.radians(-spread + 2.0 * spread * i / (n_back - 1))
        d = (-0.42 * abs(math.cos(th)) - 0.15, math.sin(th), math.cos(th))
        base = (-0.035, 0.04 * math.sin(th), 0.07 + 0.015 * math.cos(th))
        ln = length * (1.0 - 0.15 * abs(math.sin(th)) ** 2)
        plume(pr, hc, B_HEAD, base, d, ln, 0.066, (0, 4, 5)[i % 3])
    fs = spread * 0.62
    for i in range(9):
        th = math.radians(-fs + 2.0 * fs * i / 8)
        d = (-0.2 * math.cos(th), math.sin(th), math.cos(th))
        base = (-0.005, 0.03 * math.sin(th), 0.085)
        plume(pr, hc, B_HEAD, base, d, length * 0.66, 0.054, (1, 6)[i % 2])


def _esplendor_band(pr, P):
    _crown_cap(pr, P, 2)
    _hband(pr, P, 0.094, 0.07, 0.035, 0.016, 2)
    OV.hsph(pr, P, (0.098, 0.0, 0.082), 0.02, 3)          # central ornament
    for s in (-1.0, 1.0):
        OV.hsph(pr, P, (0.086, s * 0.042, 0.072), 0.011, 3)


@carn("carnaval_esplendor", strands=True, thr=0.8, overhang=True)
def _c_esplendor(pr, P):
    _esplendor_band(pr, P)
    _crest(pr, P)


def _crown_points(pr, P, n=7, h=0.075, sub=2, gem=3, R=0.096):
    """Points standing on the band across the front half of the head."""
    for i in range(n):
        a = math.radians(-80.0 + 160.0 * i / (n - 1))
        fx = -0.008 + R * math.cos(a)
        ry = R * math.sin(a)
        hh = h * (1.0 - 0.4 * abs(math.sin(a)))
        OV.hcap(pr, P, (fx, ry, 0.07), (fx - 0.01, ry, 0.07 + hh), 0.02, 0.007, sub)
        OV.hsph(pr, P, (fx + 0.006, ry, 0.078), 0.011, gem)


@carn("carnaval_esplendor_leque", strands=True, thr=0.8, overhang=True)
def _c_esplendor_leque(pr, P):
    _esplendor_band(pr, P)
    _crown_points(pr, P)
    _halo(pr, P)


# ---------------------------------------------------------------- penacho
# The red feather crest of A_carnival_zombies 7: plumes from a band on the
# forehead sweep up and back over the head and hang down behind it.
@carn("carnaval_penacho", strands=True, thr=0.62, overhang=True)
def _c_penacho(pr, P):
    _crown_cap(pr, P, 2)
    _hband(pr, P, 0.094, 0.065, 0.02, 0.015, 2)
    OV.hsph(pr, P, (0.096, 0.0, 0.075), 0.017, 3)
    hc = P.hc
    for i in range(9):
        k = (i - 4) / 4.0
        base = np.array((0.06 - 0.02 * abs(k), 0.05 * k, 0.085))
        pts = [base, base + (-0.05, 0.02 * k, 0.11), base + (-0.2, 0.06 * k, 0.13),
               base + (-0.32, 0.1 * k, 0.0), base + (-0.36, 0.13 * k, -0.2)]
        n = len(pts)
        _path_spheres(pr, [hc.pt(p) for p in pts], _feather_radii(n, 0.036, 0.012, 0.014),
                      0 if i % 2 == 0 else 4, B_HEAD)


# ---------------------------------------------------------------- costeiro
# The feathered back piece: a fan of plumes rising from the shoulder blades
# behind the head (torso frame, drawn per body).
@carn("carnaval_costeiro", kind="torso", frame="torso", strands=True, thr=0.8, overhang=True)
def _c_costeiro(pr, P):
    T = P.torso
    for i in range(11):
        th = math.radians(-78.0 + 156.0 * i / 10)
        d = (-0.42 * math.cos(th), math.sin(th), math.cos(th))
        base = (-0.11, 0.05 * math.sin(th), 0.3)
        ln = 0.58 * (1.0 - 0.2 * abs(math.sin(th)) ** 2)
        plume(pr, T, B_TORSO, base, d, ln, 0.045, (0, 4, 5)[i % 3])
    for i in range(7):
        th = math.radians(-60.0 + 120.0 * i / 6)
        d = (-0.25 * math.cos(th), math.sin(th), math.cos(th))
        plume(pr, T, B_TORSO, (-0.09, 0.04 * math.sin(th), 0.3), d, 0.36, 0.036, (1, 6)[i % 2])
    for s in (-1.0, 1.0):                    # the harness over the shoulders
        OV.tcap(pr, P, (-0.075, s * 0.07, 0.3), (-0.06, s * 0.1, 0.4), 0.016, 0.016, 2)
    OV.tsph(pr, P, (-0.1, 0.0, 0.3), 0.028, 3)


# ---------------------------------------------------------------- Rei Momo
# A_carnival_zombies 5: a big open gold crown - a tall band, seven points
# with a ball on each tip, red gems - over a dark gold lining.
@carn("carnaval_coroa")
def _c_coroa(pr, P):
    OV.shell(pr, P, 0.09, OV.clip("head", lambda f, r, u: u > 0.05), 1)
    OV.hsph(pr, P, (-0.012, 0.0, 0.085), 0.074, 1)
    R = 0.098
    for i in range(40):
        a = 2.0 * math.pi * i / 40
        for uu in (0.058, 0.076, 0.094, 0.108):
            OV.hsph(pr, P, (-0.01 + R * math.cos(a), R * math.sin(a), uu), 0.014, 0)
    n = 7
    for i in range(n):
        a = 2.0 * math.pi * i / n
        x, y = -0.01 + R * math.cos(a), R * math.sin(a)
        OV.hcap(pr, P, (x, y, 0.1), (x * 1.07, y * 1.07, 0.172), 0.024, 0.006, 0)
        OV.hsph(pr, P, (x * 1.07, y * 1.07, 0.18), 0.015, 0)
        b = a + math.pi / n
        OV.hsph(pr, P, (-0.01 + (R + 0.01) * math.cos(b), (R + 0.01) * math.sin(b), 0.082), 0.012, 3)


def _down_local(F):
    return F.A.T @ np.array([0.0, 0.0, -1.0])


@carn("carnaval_capa", kind="torso", frame="torso")
def _c_capa(pr, P):
    """Rei Momo's long cape: from the shoulders down the back to the calves,
    hanging with gravity, a cream trim along its edges."""
    T = P.torso
    down = _n(_down_local(T))
    rows, length = 30, 0.98
    for j in range(rows + 1):
        t = j / rows
        half = 0.17 + 0.13 * t
        back = 0.05 + 0.1 * min(1.0, t / 0.35) + 0.03 * t
        cols = 10 + int(8 * t)
        for c in range(cols + 1):
            s = -1.0 + 2.0 * c / cols
            top = np.array((-0.03 - 0.03 * (1.0 - s * s), s * half, 0.41))
            p = top + down * length * t + np.array((-back, 0.0, 0.0))
            edge = c in (0, cols) or j == rows
            pr.sphere(T.pt(p), 0.045 if not edge else 0.034, 1 if edge else 0, B_TORSO, 1, 0)
    for s in (-1.0, 1.0):                    # clasp at each shoulder
        OV.tsph(pr, P, (0.0, s * 0.13, 0.41), 0.02, 3)


# ---------------------------------------------------------------- pirate
# A_carnival_zombies 6: the black pirate hat of the carnival shops - a tall
# front flap with a gold edge and the white crossed bones, a lower back
# flap, the two meeting in points that stick out at the sides.
def _flap_pt(a, t, x, h, lean, out=0.0):
    """Head-local point of a hat flap at azimuth [param a] (degrees, 0 =
    forward), [param t] 0..1 up the flap, [param x] -1..1 along it."""
    ar = math.radians(a)
    r0 = 0.106 + 0.065 * abs(math.sin(ar)) ** 3
    ub = 0.04 + 0.012 * max(0.0, math.cos(ar))
    hh = h * (1.0 - x * x) ** 0.8 + 0.012
    rr = r0 - lean * t * (1.0 - x * x) + out
    return (-0.01 + rr * math.cos(ar), rr * math.sin(ar), ub + hh * t)


def _flap(pr, P, a0, a1, h, lean, n=44, rows=9):
    for i in range(n + 1):
        a = a0 + (a1 - a0) * i / n
        x = 2.0 * i / n - 1.0
        for k in range(rows + 1):
            OV.hsph(pr, P, _flap_pt(a, k / rows, x, h, lean), 0.012, 0)
        OV.hsph(pr, P, _flap_pt(a, 1.0, x, h, lean), 0.014, 1)


@carn("carnaval_tricornio")
def _c_tricornio(pr, P):
    c = OV.clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [0.025, 0.06]))
    OV.hcap(pr, P, (-0.012, 0.0, 0.0), (-0.012, 0.0, 0.08), 0.1, 0.09, cid=c)
    for i in range(72):                       # the brim between crown and flaps
        a = 360.0 * i / 72
        for k in range(4):
            p = _flap_pt(a, 0.0, 1.0, 0.0, 0.0)
            w = k / 3.0
            OV.hsph(pr, P, (-0.01 + (p[0] + 0.01) * (0.95 * w + (1 - w) * 0.1 / math.hypot(p[0] + 0.01, p[1])),
                            p[1] * (0.95 * w + (1 - w) * 0.1 / math.hypot(p[0] + 0.01, p[1])), p[2]), 0.012, 0)
    _flap(pr, P, -90.0, 90.0, 0.1, 0.03)
    _flap(pr, P, 90.0, 270.0, 0.07, 0.02)
    # the crossed bones and the skull on the front flap
    for s in (-1.0, 1.0):
        a0 = _flap_pt(-17.0 * s, 0.3, -0.19 * s, 0.1, 0.03, 0.006)
        a1 = _flap_pt(17.0 * s, 0.82, 0.19 * s, 0.1, 0.03, 0.006)
        OV.hcap(pr, P, a0, a1, 0.008, 0.008, 2)
        OV.hsph(pr, P, a0, 0.011, 2)
        OV.hsph(pr, P, a1, 0.011, 2)
    OV.hsph(pr, P, _flap_pt(0.0, 0.58, 0.0, 0.1, 0.03, 0.004), 0.016, 2)


@carn("carnaval_tapa_olho")
def _c_tapa_olho(pr, P):
    OV.hsph(pr, P, (0.07, 0.031, -0.004), 0.024, 0, OV.clip("head", lambda f, r, u: f > 0.06))
    for i in range(24):
        a = 2.0 * math.pi * i / 24
        fr = 0.5 + 0.5 * math.cos(a)
        R = 0.09
        OV.hsph(pr, P, (-0.006 + R * math.cos(a), R * math.sin(a), 0.045 - 0.05 * fr), 0.006, 0)


# ---------------------------------------------------------------- malandro
# B_carnival_zombies 3: a yellow straw boater - straight crown, flat top,
# wide flat brim - with a broad dark band.
@carn("carnaval_panama", post=OV._band(0.036, 0.078))
def _c_panama(pr, P):
    c = OV.clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [0.028, 0.062]))
    R = 0.097
    for uu in np.arange(0.03, 0.125, 0.011):
        for i in range(52):
            a = 2.0 * math.pi * i / 52
            OV.hsph(pr, P, (-0.012 + R * math.cos(a), R * math.sin(a), float(uu)), 0.014, cid=c)
    for rr in (0.0, 0.022, 0.044, 0.066, 0.086):
        n = max(1, int(2.0 * math.pi * rr / 0.016))
        for i in range(n):
            a = 2.0 * math.pi * i / n
            OV.hsph(pr, P, (-0.012 + rr * math.cos(a), rr * math.sin(a), 0.122), 0.016)
    OV._ring(pr, P, 0.103, 0.17, 0.035, 0.03, n=56, steps=6, rad=0.013, front_cut=0.25,
             front_lift=0.035)


# ---------------------------------------------------------------- clown
@carn("carnaval_peruca", strands=True, thr=0.55)
def _c_peruca(pr, P):
    OV.shell(pr, P, 0.09, OV.clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [0.02, 0.055])), 1)
    rng = np.random.default_rng(7)
    for s in (-1.0, 1.0):
        for k in range(26):
            v = rng.normal(size=3) * (0.032, 0.035, 0.04)
            OV.hsph(pr, P, (-0.03 + v[0], s * (0.11 + abs(v[1])), 0.01 + v[2]), 0.03 + rng.random() * 0.014, 0)
    for k in range(18):                       # the back of the head
        v = rng.normal(size=3) * (0.02, 0.05, 0.03)
        OV.hsph(pr, P, (-0.1 - abs(v[0]), v[1], -0.005 + v[2]), 0.03 + rng.random() * 0.01, 0)


def _paint(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    eye = np.zeros(len(f), dtype=bool)
    for s in (-1.0, 1.0):
        eye |= np.hypot(r - s * 0.031, (u + 0.004) * 0.85) < 0.021
    mouth = (u < -0.052) & (u > -0.092) & (np.abs(r) < 0.032) & (f > 0.05)
    nose = (f > 0.075) & (np.abs(r) < 0.013) & (u > -0.045) & (u < -0.012)
    sub = np.where((sub == 0) & eye, 2, sub)
    sub = np.where((sub == 0) & mouth, 3, sub)
    sub = np.where((sub == 0) & nose, 1, sub)
    return sub, ob


C_FACE = OV.clip("head", lambda f, r, u: (f > 0.015) & (u < 0.075) & (np.abs(r) < 0.082))


@carn("carnaval_maquiagem", post=_paint)
def _c_maquiagem(pr, P):
    """Face paint (clown white, skull): a thin layer over the face."""
    OV.shell(pr, P, 0.091, C_FACE, 0)
    OV.hcap(pr, P, (0.02, 0.0, -0.04), (0.026, 0.0, -0.066), 0.065, 0.059, 0, C_FACE)
    OV.hsph(pr, P, (0.087, 0.0, -0.03), 0.017, 1)


@carn("carnaval_gola_palhaco", kind="torso", frame="torso")
def _c_gola(pr, P):
    for i in range(30):
        a = 2.0 * math.pi * i / 30
        rr = 0.032 if i % 2 == 0 else 0.026
        R = 0.085
        OV.tsph(pr, P, (0.01 + R * math.cos(a), R * math.sin(a) * 1.15, 0.425 - 0.01 * (i % 2)), rr, i % 2)


# ---------------------------------------------------------------- mask, lei
def _mask_holes(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    hole = np.zeros(len(f), dtype=bool)
    for s in (-1.0, 1.0):
        hole |= np.hypot(r - s * 0.031, (u + 0.002) * 1.4) < 0.0135
    rim = ((u > 0.026) | (u < -0.024)) & (sub == 0)
    sub = np.where(rim, 1, sub)
    sub = np.where(hole & (sub <= 1), 2, sub)
    # sequins and gold catch the light: keep the mask bright
    ob = np.where(sub <= 1, np.maximum(ob, 2.4), ob)
    return sub, ob


@carn("carnaval_mascara", post=_mask_holes)
def _c_mascara(pr, P):
    """Carnival eye mask (the gold mask on the trio truck): a domino over
    the eyes with upswept wing tips, a trim and gems."""
    R = 0.088
    cm = OV.clip("head", lambda f, r, u: f > 0.02)
    for i in range(25):
        r = -0.094 + 0.188 * i / 24
        q = min(1.0, abs(r) / 0.088)
        f = math.sqrt(max(0.0, R * R - min(abs(r), 0.086) ** 2)) - 0.002
        up = 0.035 * q ** 3
        for du in (-0.02, -0.006, 0.008, 0.022):
            OV.hsph(pr, P, (f, r, du + up), 0.015, 0, cm)
    for s in (-1.0, 1.0):                    # upswept wing tips with a gem
        OV.hcap(pr, P, (0.045, s * 0.08, 0.035), (0.015, s * 0.105, 0.09), 0.016, 0.006, 1)
        OV.hsph(pr, P, (0.07, s * 0.062, 0.03), 0.011, 3)


def _front_f(bd, z, r):
    """Torso-local front surface f at height z and lateral offset r."""
    best = None
    for (f, y0, zz), (_f2, y1, _z2), rad in OV.torso_caps(bd):
        if best is None or abs(zz - z) < abs(best[0] - z):
            best = (zz, f, y1, rad)
    _zz, f, y, rad = best
    off = max(0.0, abs(r) - y)
    return f + math.sqrt(max(0.0, rad * rad - off * off))


@carn("carnaval_colar_havaiano", kind="torso", frame="torso")
def _c_colar(pr, P):
    """Flower lei: from the sides of the neck down to the chest and back."""
    bd = OV._sh(P)
    n = 30
    for i in range(n):
        a = 2.0 * math.pi * i / n
        r = 0.085 * math.sin(a)
        front = max(0.0, math.cos(a))
        z = 0.415 - 0.13 * front ** 1.5
        if math.cos(a) > 0.0:
            f = _front_f(bd, z, r) + 0.012
            if bd["bust"] is not None and z < 0.33:
                f = max(f, bd["bust"][0][0] + bd["bust"][1] * 0.7)
        else:
            f = -0.03 + 0.07 * math.cos(a)
        OV.tsph(pr, P, (f, r, z), 0.02, (0, 1, 4, 5)[i % 4])
        if i % 2 == 1:
            OV.tsph(pr, P, (f - 0.004, r * 1.06, z - 0.012), 0.011, 2)
