"""DEAD CITY - clothing shells (v0.7.1) for gen_characters.py.

A shell is the volume of a garment: the body's own spheres, inflated per
part, plus pieces the body does not have (a hood lying on the back, a
collar, the tails of a coat, cargo pockets, a sneaker's sole, a boot
shaft). gen_characters ray-casts a shell together with the body, keeps the
texels where the shell is in front, and encodes them exactly like the body
(R shade, G part * 16 + u, B v * 16 + n), so the palette shader paints them
with the garment's own colours and patterns (src/shaders/
canvas_char_palette.gdshader, shell_layer). One shell serves many garments:
the wardrobe's cover ranges decide which parts show, so the "shirt" shell is
a tank top, a T-shirt, a polo or a long-sleeved shirt.

Extra part ids used only by shells:
    12 hood (lying on the back)   13 tails (jacket hem, parka, coat)
    14 collar                      15 cargo pockets
Their v runs: hood and collar bottom -> top; tails top (waist) -> bottom
(knee); pockets top -> bottom.

Shells are drawn per sex (sheet "shell_<name>" and "shell_<name>_f").
"""
from __future__ import annotations

import math

import numpy as np

BUILD: dict = {}            # set by gen_characters (body build per sex)

P_TORSO, P_UARM, P_FARM, P_HAND, P_HIPS, P_THIGH, P_SHIN, P_FOOT = 3, 4, 5, 6, 7, 8, 9, 10
P_HOOD, P_TAILS, P_COLLAR, P_POCKET = 12, 13, 14, 15
B_PELVIS, B_TORSO = 0, 1
B_THIGH = {1.0: 10, -1.0: 13}
B_SHIN = {1.0: 11, -1.0: 14}
B_FOOT = {1.0: 12, -1.0: 15}

# v ranges of the extra parts (bone-local z, metres), merged into PART_V.
EXTRA_V = {P_HOOD: (0.36, 0.50), P_TAILS: (0.05, -0.43), P_COLLAR: (0.40, 0.50), P_POCKET: (0.30, 0.13)}

SHELLS: dict = {}           # name -> dict(build, region, post)


def shell(name, region, post=None):
    def deco(fn):
        SHELLS[name] = dict(build=fn, region=region, post=post)
        return fn
    return deco


def _ramp(a, b):
    """f(t) -> value going linearly from a (t = 0) to b (t = 1)."""
    return lambda t: a + (b - a) * t


def inflate(pr, P, spec, part_v):
    """Copies the body's spheres of the parts in [param spec] ({part: (add(t),
    min_radius(t))}), each grown by add and to at least min_radius, where t
    is 0..1 along the part (see PART_V)."""
    C, R, PART, _L, BONE, _CL = P.prims.arrays()
    for i in range(len(R)):
        part = int(PART[i])
        if part not in spec:
            continue
        b = P.bones[int(BONE[i])]
        z = C[i][2] if part == P_FOOT else float((C[i] - b.o) @ b.A[:, 2])
        lo, hi = part_v[part]
        t = min(max((z - lo) / (hi - lo), 0.0), 1.0)
        add, minr = spec[part]
        r = max(R[i] + add(t), minr(t) if minr else 0.0)
        pr.sphere(C[i], r, part, int(BONE[i]), layer=1)


def ring(pr, centre_fn, n, r_sphere, part, bone, gap=0.0):
    """n spheres on a closed curve centre_fn(theta) (theta 0 = front, in
    radians), leaving out |theta| < gap at the front."""
    for i in range(n):
        th = 2.0 * math.pi * i / n
        a = math.atan2(math.sin(th), math.cos(th))
        if abs(a) < gap:
            continue
        pr.sphere(centre_fn(th), r_sphere, part, bone, layer=1)


# ---------------------------------------------------------------- pieces
def hood_down(pr, P, size=1.0):
    """A hood lying on the upper back: a roll around the back of the neck and
    a flap hanging between the shoulder blades."""
    T = P.torso
    s = size
    for th in np.radians(np.linspace(65.0, 295.0, 17)):     # side, behind the neck, other side
        rad = 0.072 * s
        pr.sphere(T.pt((0.004 + rad * math.cos(th), rad * math.sin(th), 0.432)), 0.032 * s, P_HOOD, B_TORSO,
                  layer=1)
    for i in range(6):
        z = 0.43 - 0.016 * i
        pr.sphere(T.pt((-0.095 - 0.004 * i, 0.0, z)), 0.04 * s - 0.002 * i, P_HOOD, B_TORSO, layer=1)


def collar(pr, P, z0, z1, rad, r_sphere, gap_deg):
    T = P.torso
    for z in np.linspace(z0, z1, max(2, int((z1 - z0) / 0.012) + 1)):
        ring(pr, lambda th, zz=z: T.pt((0.006 + rad * math.cos(th), rad * math.sin(th), zz)), 22, r_sphere,
             P_COLLAR, B_TORSO, math.radians(gap_deg))


def tails(pr, P, length, flare, thick=0.036, opening=(0.0, 0.0)):
    """Coat tails hanging from the waist (pelvis frame), down to pelvis
    z = 0.05 - length: an ellipse that follows the waist, then the hips, then
    widens by [param flare]. [param opening] (degrees at the waist, at the
    hem) leaves the front open, so a long coat parts over the legs instead
    of closing like a skirt."""
    bd = BUILD[P.sex]
    Pv = P.pelvis
    waist = bd["waist_y"] + bd["waist_r"][1] + 0.012
    hips = bd["pel_half"] + bd["pel_r"] - 0.006
    depth0, depth1 = bd["waist_r"][1] + 0.006, bd["pel_r"] + 0.014
    n_z = max(2, int(length / 0.014) + 1)
    for k, z in enumerate(np.linspace(0.05, 0.05 - length, n_z)):
        t = k / max(1, n_z - 1)
        e = min(max((0.05 - z) / 0.09, 0.0), 1.0)
        e = e * e * (3.0 - 2.0 * e)
        hw = waist + (hips - waist) * e + flare * t
        dp = depth0 + (depth1 - depth0) * e + flare * 0.55 * t
        gap = math.radians(opening[0] + (opening[1] - opening[0]) * math.sqrt(t))
        ring(pr, lambda th, zz=z, a=hw, b=dp: Pv.pt((0.01 + b * math.cos(th), a * math.sin(th), zz)), 72,
             thick, P_TAILS, B_PELVIS, gap)


def pockets(pr, P, t0=0.42, t1=0.62, out=0.012):
    bd = BUILD[P.sex]
    for s in (1.0, -1.0):
        th = P.bones[B_THIGH[s]]
        side = P.pelvis.A[:, 1] * s
        for t in np.linspace(t0, t1, 5):
            z = 0.43 * t
            rr = bd["thigh_r"][0] + (bd["thigh_r"][1] - bd["thigh_r"][0]) * t
            for fo in (-0.018, 0.0, 0.018):
                c = th.pt((fo, 0.0, z)) + side * (rr + out)
                pr.sphere(c, 0.026, P_POCKET, B_THIGH[s], layer=1)


def hem_extend(pr, P, length, r0, r1, part=P_SHIN):
    """Trouser legs carried on below the ankle (over the shoe)."""
    for s in (1.0, -1.0):
        b = P.bones[B_SHIN[s]]
        a = b.o + b.A[:, 2] * 0.42
        e = a + b.A[:, 2] * length
        pr.capsule(a, e, r0, r1, part, B_SHIN[s], layer=1)


def shoe(pr, P, s, size, sole=0.02, high=0.0, shaft_r=0.0):
    """A shoe around foot [param s]: upper, a thicker flat sole and, for
    boots, a shaft up the shin."""
    fm = BUILD[P.sex]["foot"]
    F = P.bones[B_FOOT[s]]
    k = fm * size
    pr.capsule(F.pt((-0.058 * fm, 0.0, -0.046)), F.pt((0.045 * fm, 0.0, -0.044)), 0.047 * k, 0.049 * k, P_FOOT,
               B_FOOT[s], layer=1)
    pr.capsule(F.pt((0.045 * fm, 0.0, -0.044)), F.pt((0.152 * fm, 0.0, -0.05)), 0.049 * k, 0.037 * k, P_FOOT,
               B_FOOT[s], layer=1)
    for side in (-1.0, 1.0):
        pr.capsule(F.pt((-0.06 * fm, side * 0.016, -0.072)), F.pt((0.16 * fm, side * 0.014, -0.074)),
                   sole, sole, P_FOOT, B_FOOT[s], layer=1)
    pr.sphere(F.pt((-0.012, 0.0, 0.004)), 0.046 * k, P_FOOT, B_FOOT[s], layer=1)
    if high > 0.0:
        sh = P.bones[B_SHIN[s]]
        for t in np.linspace(0.0, high, max(2, int(high / 0.012) + 1)):
            pr.sphere(sh.pt((0.0, 0.0, 0.42 - t)), shaft_r, P_FOOT, B_SHIN[s], layer=1)


# ---------------------------------------------------------------- torso
@shell("shirt", "torso")
def _shirt(pr, P, pv):
    """T-shirt, polo, shirt, tank top, long sleeves: thin, a low folded collar."""
    inflate(pr, P, {P_TORSO: (_ramp(0.012, 0.01), None), P_UARM: (_ramp(0.013, 0.008), None),
                    P_FARM: (_ramp(0.007, 0.008), None)}, pv)
    collar(pr, P, 0.425, 0.44, 0.06, 0.013, 30.0)


@shell("sweatshirt", "torso")
def _sweatshirt(pr, P, pv):
    """Sweatshirt and hoodie: thick, ribbed hem and cuffs, the hood on the back."""
    inflate(pr, P, {P_TORSO: (_ramp(0.022, 0.02), None), P_UARM: (_ramp(0.022, 0.017), None),
                    P_FARM: (lambda t: 0.016 + (0.008 if t > 0.82 else 0.0), None)}, pv)
    T = P.torso
    bd = BUILD[P.sex]
    for s in (-1.0, 1.0):     # ribbed hem
        pr.capsule(T.pt((0.0, s * bd["waist_y"], 0.02)), T.pt((0.0, -s * 0.0, 0.02)), bd["waist_r"][1] + 0.024,
                   bd["waist_r"][1] + 0.024, P_TORSO, B_TORSO, layer=1)
    hood_down(pr, P)
    collar(pr, P, 0.425, 0.445, 0.058, 0.015, 0.0)


@shell("jacket", "torso")
def _jacket(pr, P, pv):
    """Jackets: medium thickness, standing collar, hood on the back, tails."""
    inflate(pr, P, {P_TORSO: (_ramp(0.026, 0.024), None), P_UARM: (_ramp(0.024, 0.019), None),
                    P_FARM: (lambda t: 0.018 + (0.005 if t > 0.85 else 0.0), None)}, pv)
    hood_down(pr, P, 1.05)
    collar(pr, P, 0.43, 0.475, 0.066, 0.017, 28.0)
    tails(pr, P, 0.46, 0.07, opening=(14.0, 48.0))


@shell("puffer", "torso")
def _puffer(pr, P, pv):
    """Puffer jackets: thick and quilted, a high padded collar and hood."""
    inflate(pr, P, {P_TORSO: (_ramp(0.05, 0.044), None), P_UARM: (_ramp(0.04, 0.032), None),
                    P_FARM: (_ramp(0.03, 0.026), None)}, pv)
    hood_down(pr, P, 1.2)
    collar(pr, P, 0.43, 0.49, 0.074, 0.026, 18.0)
    tails(pr, P, 0.3, 0.03, 0.04)


def _quilt(part, loc, v4, band):
    """Puffer quilting: a darker seam every few v steps on torso and sleeves."""
    seam = np.zeros(len(part), dtype=bool)
    seam |= (part == P_TORSO) & (np.mod(loc[:, 2] + 0.02, 0.085) < 0.016)
    seam |= ((part == P_UARM) | (part == P_FARM)) & (np.mod(loc[:, 2], 0.09) < 0.016)
    seam |= (part == P_TAILS) & (np.mod(loc[:, 2], 0.085) < 0.016)
    return np.where(seam, np.maximum(band - 1.2, 0.0), band)


SHELLS["puffer"]["post"] = _quilt


# ---------------------------------------------------------------- legs
@shell("pants", "legs")
def _pants(pr, P, pv):
    """Regular straight trousers: jeans, chinos, uniform and tactical trousers."""
    inflate(pr, P, {P_HIPS: (_ramp(0.011, 0.012), None), P_THIGH: (_ramp(0.014, 0.012), None),
                    P_SHIN: (_ramp(0.012, 0.014), _ramp(0.0, 0.05))}, pv)
    hem_extend(pr, P, 0.035, 0.05, 0.052)


@shell("loose", "legs")
def _loose(pr, P, pv):
    """Wide trousers: cargo trousers (pockets), sweatpants and baggy jeans."""
    inflate(pr, P, {P_HIPS: (_ramp(0.014, 0.016), None), P_THIGH: (_ramp(0.022, 0.024), None),
                    P_SHIN: (_ramp(0.022, 0.026), _ramp(0.0, 0.064))}, pv)
    hem_extend(pr, P, 0.04, 0.064, 0.066)
    pockets(pr, P)


@shell("joggers", "legs")
def _joggers(pr, P, pv):
    """Joggers and track trousers: roomy thigh, tapered, gathered ankle cuff."""
    inflate(pr, P, {P_HIPS: (_ramp(0.013, 0.014), None), P_THIGH: (_ramp(0.02, 0.016), None),
                    P_SHIN: (lambda t: 0.014 - 0.006 * t + (0.012 if t > 0.86 else 0.0), None)}, pv)


# ---------------------------------------------------------------- feet
@shell("sneaker", "feet")
def _sneaker(pr, P, pv):
    """Chunky trainers with a thick sole."""
    for s in (1.0, -1.0):
        shoe(pr, P, s, 1.0, 0.024)


@shell("boot", "feet")
def _boot(pr, P, pv):
    """Boots: a shaft up the shin (the cover range sets ankle or calf height)."""
    for s in (1.0, -1.0):
        shoe(pr, P, s, 1.04, 0.024, 0.24, BUILD[P.sex]["shin_r"][1] + 0.022)
