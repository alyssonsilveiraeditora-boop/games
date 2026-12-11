"""DEAD CITY - character overlay shapes (hair, beards, headwear, eyewear,
masks, neck wear, vests, belts, jewellery, backpacks) for gen_characters.py.

Every overlay is a set of spheres (capsules are sphere sweeps) placed in the
puppet's head, torso or pelvis frame, optionally clipped by a predicate on
the hit point's local coordinates. gen_characters ray-casts each overlay on
its own, keeps it where it is in front of the body, and writes one packed
sheet per overlay:

    R = grey shade, G = sub-part * 32 + 16, B = head-local height code, A

Sub-parts 0..6 are separately coloured pieces (0 = main colour, 1 = second
colour such as a brim, mesh or stubble, 2 = detail such as a logo or a tie,
3 = metal or a visor); 7 is the outline. The game colours each sub-part
(src/shaders/canvas_char_overlay.gdshader). The height code lets the game
hide hair above a hat's band.

Frames: head-local (f, r, u) is forward / right / up from the head centre
(cranium top u = 0.11, face front f = 0.08, chin u = -0.118); torso-local
(f, r, z) has z up from the torso root (shoulder line z = 0.39, neck base
z = 0.435); pelvis-local z = 0 at the hip joints.

kind "head": one sheet fits both sexes (same head). kind "torso": drawn per
sex (sheet name + "_f" for the female body).
"""
from __future__ import annotations

import math

import numpy as np

B_PELVIS, B_TORSO, B_NECK, B_HEAD = 0, 1, 2, 3
CRA, CRB = (-0.006, 0.0, -0.01), (-0.01, 0.0, 0.026)     # cranium capsule axis (head-local)

SPECS: dict = {}            # name -> spec (build, kind, frame, strands, strand_thr, post, seed)
CLIPS: list = [None]        # clip id -> (frame name, predicate(f, r, u) -> keep)


def _hash(*ints):
    h = np.uint64(0x9E3779B97F4A7C15)
    for k, v in enumerate(ints):
        v = np.asarray(v).astype(np.int64).astype(np.uint64)
        h = h ^ (v * np.uint64(0x85EBCA77C2B2AE63 + 2 * k + 1))
        h = (h ^ (h >> np.uint64(29))) * np.uint64(0xBF58476D1CE4E5B9)
        h = h ^ (h >> np.uint64(32))
    return (h & np.uint64(0xFFFFFF)).astype(np.float64) / float(0x1000000)


def clip(frame, fn):
    CLIPS.append((frame, fn))
    return len(CLIPS) - 1


def overlay(name, kind="head", frame="head", strands=False, thr=0.72, post=None, printable=False):
    """printable: also write a print map ("print_<name>"), so a vest can
    carry a print image on its front (main sub-part only)."""
    def deco(fn):
        SPECS[name] = dict(build=fn, kind=kind, frame=frame, strands=strands, strand_thr=thr, post=post,
                           seed=len(SPECS) + 1, print=printable)
        return fn
    return deco


def _n(v):
    v = np.asarray(v, dtype=float)
    n = float(np.linalg.norm(v))
    return v / n if n > 1e-9 else v


def shell(pr, P, R, cid, sub=0, a=CRA, b=CRB, step=0.012):
    pr.capsule(P.hc.pt(a), P.hc.pt(b), R, R, sub, B_HEAD, 1, cid, step)


def hcap(pr, P, a, b, ra, rb, sub=0, cid=0, step=0.011):
    pr.capsule(P.hc.pt(a), P.hc.pt(b), ra, rb, sub, B_HEAD, 1, cid, step)


def hsph(pr, P, c, r, sub=0, cid=0):
    pr.sphere(P.hc.pt(c), r, sub, B_HEAD, 1, cid)


def tcap(pr, P, a, b, ra, rb, sub=0, cid=0, step=0.011):
    pr.capsule(P.torso.pt(a), P.torso.pt(b), ra, rb, sub, B_TORSO, 1, cid, step)


def tsph(pr, P, c, r, sub=0, cid=0):
    pr.sphere(P.torso.pt(c), r, sub, B_TORSO, 1, cid)


def fib(n):
    """n unit vectors spread evenly over the sphere."""
    out = []
    for i in range(n):
        y = 1.0 - 2.0 * (i + 0.5) / n
        rad = math.sqrt(max(0.0, 1.0 - y * y))
        th = math.pi * (3.0 - math.sqrt(5.0)) * i
        out.append(np.array([math.cos(th) * rad, math.sin(th) * rad, y]))
    return out


def down_in_head(P):
    """World 'down' (gravity) in head-local coordinates."""
    return P.hc.A.T @ np.array([0.0, 0.0, -1.0])


def hang(P, start, length, back=0.3):
    """Head-local end point of something hanging from [param start]: gravity,
    draped slightly away from the face."""
    d = _n(down_in_head(P) + np.array([-back, 0.0, 0.0]))
    return tuple(np.asarray(start) + d * length)


# --------------------------------------------------------------------------
# Hair lines (head-local predicates)
# --------------------------------------------------------------------------
def _line(f, fp):
    return np.interp(f, [-0.06, -0.02, 0.02, 0.05, 0.07], fp)


def _short(f, r, u):
    side_burn = (np.abs(r) > 0.06) & (f > -0.012) & (f < 0.035) & (u > -0.03)
    return (u > _line(f, [-0.075, -0.035, 0.012, 0.045, 0.05])) | side_burn


def _buzz(f, r, u):
    side_burn = (np.abs(r) > 0.06) & (f > -0.01) & (f < 0.03) & (u > -0.022)
    return (u > _line(f, [-0.065, -0.025, 0.016, 0.052, 0.058])) | side_burn


def _face(f, r, u, top=0.048, wide=0.074):
    return (f > 0.015) & (u < top) & (np.abs(r) < wide)


C_SHORT = clip("head", _short)
C_BUZZ = clip("head", _buzz)
C_LONG = clip("head", lambda f, r, u: ~_face(f, r, u) & (u > -0.16))
C_CURLY = clip("head", lambda f, r, u: u > _line(f, [-0.065, -0.025, 0.018, 0.04, 0.046]))
C_MEDIUM = clip("head", lambda f, r, u: ~_face(f, r, u, 0.05) & (u > -0.085))
C_FLOW = clip("head", lambda f, r, u: ~_face(f, r, u, 0.06) & (u > -0.075))
C_BOB = clip("head", lambda f, r, u: ~_face(f, r, u, 0.045) & (u > -0.115))
C_SLICK = clip("head", lambda f, r, u: ~_face(f, r, u, 0.055) & (u > -0.06))
C_TOP_ONLY = {h: clip("head", (lambda hh: lambda f, r, u: _short(f, r, u) & (u > hh))(h))
              for h in (-0.03, 0.0, 0.035, 0.045)}
C_SIDES_BELOW = {h: clip("head", (lambda hh: lambda f, r, u: _buzz(f, r, u) & (u <= hh + 0.004))(h))
                 for h in (-0.03, 0.0, 0.035, 0.045, 0.2)}
C_STRIP = clip("head", lambda f, r, u: _short(f, r, u) & (np.abs(r) < 0.03))


def _bumps(pr, P, n, centre, radii, r_bump, keep, sub=0, seed=0, jitter=0.0):
    """Bumps of radius r_bump on an ellipsoid (head-local), where keep(f, r, u)."""
    c = np.asarray(centre)
    for i, v in enumerate(fib(n)):
        loc = c + v * np.asarray(radii)
        if jitter:
            j = _hash(np.array([i]), np.array([seed]))[0]
            loc = c + v * np.asarray(radii) * (1.0 - jitter * j)
        if keep(loc[0], loc[1], loc[2]):
            hsph(pr, P, loc, r_bump, sub)


def _not_face(f, r, u, top=0.05):
    return not ((f > 0.03) and (u < top) and (abs(r) < 0.08))


# ---------------------------------------------------------------- hair
@overlay("hair_short", strands=True)
def _h_short(pr, P):
    shell(pr, P, 0.097, C_SHORT)


@overlay("hair_long", strands=True)
def _h_long(pr, P):
    _long_base(pr, P)


def _long_base(pr, P, r_lock=0.045, length=0.19):
    shell(pr, P, 0.099, C_LONG)
    pts = []
    for rr in (-0.066, -0.033, 0.0, 0.033, 0.066):
        a = (-0.05, rr, 0.0)
        m = (-0.085, rr * 1.1, -0.06)
        hcap(pr, P, a, m, 0.05, r_lock)
        e = hang(P, m, length)
        hcap(pr, P, m, (e[0], e[1] + rr * 0.25, e[2]), r_lock, 0.032)
        pts.append((m, e))
    for s in (-1.0, 1.0):
        a = (0.012, s * 0.084, 0.0)
        e = hang(P, a, length - 0.03, 0.15)
        hcap(pr, P, a, (e[0] - 0.03, e[1] + s * 0.01, e[2]), 0.032, 0.026)
        pts.append((a, e))
    return pts


@overlay("hair_curly", strands=True)
def _h_curly(pr, P):
    shell(pr, P, 0.1, C_CURLY)
    _bumps(pr, P, 150, (-0.008, 0.0, 0.008), (0.104, 0.104, 0.112), 0.03,
           lambda f, r, u: _line(np.array([f]), [-0.065, -0.025, 0.018, 0.04, 0.046])[0] < u and u > -0.08)


@overlay("hair_buzz", strands=True, thr=0.55)
def _h_buzz(pr, P):
    shell(pr, P, 0.091, C_BUZZ)


@overlay("hair_buzz_low", strands=True, thr=0.45)
def _h_buzz_low(pr, P):
    shell(pr, P, 0.088, C_BUZZ, sub=1)


def _fade(h):
    def build(pr, P):
        shell(pr, P, 0.097, C_TOP_ONLY[h])
        shell(pr, P, 0.089, C_SIDES_BELOW[h], sub=1)
    return build


overlay("hair_fade_low", strands=True)(_fade(-0.03))
overlay("hair_fade_mid", strands=True)(_fade(0.0))
overlay("hair_fade_high", strands=True)(_fade(0.035))


@overlay("hair_crew", strands=True)
def _h_crew(pr, P):
    shell(pr, P, 0.097, C_TOP_ONLY[0.0])
    shell(pr, P, 0.091, C_SIDES_BELOW[0.0], sub=0)
    hsph(pr, P, (0.035, 0.0, 0.085), 0.045)
    hsph(pr, P, (0.0, 0.0, 0.09), 0.05)


def _social(pr, P):
    shell(pr, P, 0.098, C_SHORT)
    for c, r in (((0.03, -0.03, 0.088), 0.05), ((-0.015, -0.02, 0.095), 0.05), ((0.045, 0.02, 0.08), 0.042)):
        hsph(pr, P, c, r)


overlay("hair_social", strands=True)(_social)


def _part_line(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    line = (np.abs(r - 0.036) < 0.007) & (f > -0.03) & (u > 0.05)
    return np.where(line, 1, sub), ob


overlay("hair_side_part", strands=True, post=_part_line)(_social)


@overlay("hair_textured", strands=True, thr=0.6)
def _h_textured(pr, P):
    shell(pr, P, 0.097, C_SHORT)
    _bumps(pr, P, 90, (-0.006, 0.0, 0.01), (0.1, 0.1, 0.105), 0.02, lambda f, r, u: u > 0.045)


@overlay("hair_wavy", strands=True)
def _h_wavy(pr, P):
    shell(pr, P, 0.102, C_MEDIUM)
    for i in range(16):
        a = math.pi * (0.25 + 1.5 * i / 15.0)
        hsph(pr, P, (0.1 * math.cos(a) - 0.005, 0.098 * math.sin(a), -0.065 + 0.012 * (i % 2)), 0.026)
    _bumps(pr, P, 50, (-0.006, 0.0, 0.01), (0.103, 0.103, 0.107), 0.024, lambda f, r, u: u > 0.04)


@overlay("hair_curtains", strands=True)
def _h_curtains(pr, P):
    shell(pr, P, 0.1, clip("head", lambda f, r, u: ~_face(f, r, u, 0.05) & (u > -0.045)))
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.07, s * 0.012, 0.09), (0.09, s * 0.05, 0.035), 0.024, 0.016)
        hcap(pr, P, (0.09, s * 0.05, 0.035), (0.07, s * 0.075, -0.01), 0.016, 0.014)


@overlay("hair_flow", strands=True)
def _h_flow(pr, P):
    shell(pr, P, 0.1, C_FLOW)
    hcap(pr, P, (-0.06, 0.0, 0.02), hang(P, (-0.085, 0.0, -0.04), 0.07), 0.055, 0.045)
    for s in (-1.0, 1.0):
        hcap(pr, P, (-0.03, s * 0.07, 0.0), hang(P, (-0.05, s * 0.08, -0.05), 0.05), 0.035, 0.03)


@overlay("hair_messy", strands=True, thr=0.62)
def _h_messy(pr, P):
    shell(pr, P, 0.101, C_MEDIUM)
    _bumps(pr, P, 70, (-0.006, 0.0, 0.0), (0.104, 0.104, 0.11), 0.027,
           lambda f, r, u: (u > -0.07) and _not_face(f, r, u, 0.05), seed=3, jitter=0.15)


@overlay("hair_kinky_short", strands=True, thr=0.55)
def _h_kinky_s(pr, P):
    shell(pr, P, 0.097, C_SHORT)
    _bumps(pr, P, 200, (-0.006, 0.0, 0.01), (0.098, 0.098, 0.103), 0.016,
           lambda f, r, u: _short(np.array([f]), np.array([r]), np.array([u]))[0])


@overlay("hair_kinky_medium", strands=True, thr=0.55)
def _h_kinky_m(pr, P):
    shell(pr, P, 0.105, C_CURLY)
    _bumps(pr, P, 200, (-0.01, 0.0, 0.02), (0.112, 0.112, 0.118), 0.026,
           lambda f, r, u: _line(np.array([f]), [-0.065, -0.025, 0.018, 0.04, 0.046])[0] < u and u > -0.07)


@overlay("hair_high_top", strands=True, thr=0.55)
def _h_high_top(pr, P):
    shell(pr, P, 0.089, C_SIDES_BELOW[0.0], sub=1)
    top = clip("head", lambda f, r, u: (u > 0.0) & (u < 0.245) & _short(f, r, u))
    hcap(pr, P, (-0.012, 0.0, 0.0), (-0.012, 0.0, 0.2), 0.092, 0.096, cid=top)
    _bumps(pr, P, 90, (-0.012, 0.0, 0.12), (0.094, 0.094, 0.12), 0.02, lambda f, r, u: 0.02 < u < 0.24)


@overlay("hair_curly_medium", strands=True)
def _h_curly_m(pr, P):
    shell(pr, P, 0.11, C_CURLY)
    _bumps(pr, P, 170, (-0.01, 0.0, 0.0), (0.125, 0.122, 0.13), 0.035,
           lambda f, r, u: (u > -0.065) and _not_face(f, r, u, 0.05))


@overlay("hair_curly_big", strands=True)
def _h_curly_big(pr, P):
    shell(pr, P, 0.112, C_CURLY)
    _bumps(pr, P, 190, (-0.015, 0.0, -0.005), (0.145, 0.14, 0.145), 0.04,
           lambda f, r, u: (u > -0.11) and _not_face(f, r, u, 0.055))


@overlay("hair_afro", strands=True, thr=0.6)
def _h_afro(pr, P):
    shell(pr, P, 0.115, C_CURLY)
    _bumps(pr, P, 230, (-0.02, 0.0, 0.045), (0.15, 0.16, 0.15), 0.046,
           lambda f, r, u: (u > -0.06) and not ((f > 0.0) and (u < 0.06) and (abs(r) < 0.09)))


@overlay("hair_spiky", strands=True, thr=0.65)
def _h_spiky(pr, P):
    shell(pr, P, 0.095, C_SHORT)
    for i, v in enumerate(fib(60)):
        if v[2] < 0.25 or (v[0] > 0.7 and v[2] < 0.5):
            continue
        base = np.array([-0.008, 0.0, 0.01]) + v * 0.09
        tip = base + _n(v + np.array([-0.25, 0.0, 0.35])) * (0.06 + 0.02 * (i % 3) / 2.0)
        hcap(pr, P, tuple(base), tuple(tip), 0.024, 0.006)


def _dreads(length, n_side):
    def build(pr, P):
        shell(pr, P, 0.095, C_SHORT)
        for i, v in enumerate(fib(90)):
            if v[2] < -0.1 or v[2] > 0.75 or (v[0] > 0.45 and v[2] < 0.6):
                continue
            base = np.array([-0.008, 0.0, 0.01]) + v * 0.096
            ln = length * (0.85 + 0.3 * _hash(np.array([i]), np.array([7]))[0])
            out = _n(np.array([v[0], v[1], 0.0]) + 1e-6)
            mid = base + out * 0.03
            end = np.asarray(hang(P, tuple(mid), ln, 0.1)) + out * 0.02
            hcap(pr, P, tuple(base), tuple(mid), 0.017, 0.016)
            hcap(pr, P, tuple(mid), tuple(end), 0.016, 0.013)
    return build


overlay("hair_dreads_short", strands=True, thr=0.6)(_dreads(0.07, 0))
overlay("hair_dreads_long", strands=True, thr=0.6)(_dreads(0.22, 0))


@overlay("hair_mohawk", strands=True)
def _h_mohawk(pr, P):
    shell(pr, P, 0.088, C_SIDES_BELOW[0.2], sub=1)
    shell(pr, P, 0.098, C_STRIP)


@overlay("hair_mohawk_tall", strands=True)
def _h_mohawk_tall(pr, P):
    shell(pr, P, 0.088, C_SIDES_BELOW[0.2], sub=1)
    shell(pr, P, 0.096, C_STRIP)
    for i in range(9):
        th = math.radians(40.0 - 150.0 * i / 8.0)        # from the forehead over the top to the nape
        base = np.array([-0.008 + 0.094 * math.sin(th), 0.0, 0.01 + 0.094 * math.cos(th)])
        out = _n(base - np.array([-0.008, 0.0, 0.01]))
        hcap(pr, P, tuple(base), tuple(base + out * 0.085), 0.026, 0.007)


@overlay("hair_faux_hawk", strands=True)
def _h_faux_hawk(pr, P):
    shell(pr, P, 0.089, C_SIDES_BELOW[0.2], sub=1)
    shell(pr, P, 0.097, C_STRIP)
    for i in range(7):
        th = math.radians(35.0 - 120.0 * i / 6.0)
        base = np.array([-0.008 + 0.1 * math.sin(th), 0.0, 0.01 + 0.1 * math.cos(th)])
        hsph(pr, P, tuple(base), 0.036 - 0.002 * i)


@overlay("hair_undercut", strands=True)
def _h_undercut(pr, P):
    shell(pr, P, 0.101, C_TOP_ONLY[0.045])
    shell(pr, P, 0.088, C_SIDES_BELOW[0.045], sub=1)
    hcap(pr, P, (0.06, -0.03, 0.085), (-0.04, 0.03, 0.1), 0.05, 0.045)


def _side_lines(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    side = np.abs(r) > 0.05
    l1 = np.abs(u - (0.022 + 0.25 * f)) < 0.006
    l2 = np.abs(u - (0.0 + 0.25 * f)) < 0.005
    return np.where(side & (l1 | l2) & (f < 0.05), 1, sub), ob


def _freestyle(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    side = np.abs(r) > 0.045
    wave = np.abs(u - 0.025 - 0.018 * np.sin(f * 70.0)) < 0.006
    loop = np.abs(np.hypot(f + 0.03, u - 0.0) - 0.03) < 0.005
    return np.where(side & (wave | loop), 1, sub), ob


def _cornrows(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    rows = np.abs(np.mod(r + 0.2, 0.03) - 0.015) < 0.004
    return np.where(rows, 1, sub), ob


overlay("hair_lined", strands=True, thr=0.55, post=_side_lines)(lambda pr, P: shell(pr, P, 0.091, C_BUZZ))
overlay("hair_freestyle", strands=True, thr=0.55, post=_freestyle)(lambda pr, P: shell(pr, P, 0.091, C_BUZZ))


@overlay("hair_cornrows", strands=True, thr=0.5, post=_cornrows)
def _h_cornrows(pr, P):
    shell(pr, P, 0.093, C_BUZZ)


@overlay("hair_pixie", strands=True)
def _h_pixie(pr, P):
    shell(pr, P, 0.098, C_SHORT)
    hcap(pr, P, (0.06, -0.05, 0.085), (0.088, 0.045, 0.045), 0.03, 0.02)
    hsph(pr, P, (0.0, 0.0, 0.09), 0.05)


@overlay("hair_bob", strands=True)
def _h_bob(pr, P):
    shell(pr, P, 0.101, C_BOB)
    hcap(pr, P, (0.085, -0.06, 0.06), (0.085, 0.06, 0.06), 0.022, 0.022)
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.0, s * 0.09, 0.0), hang(P, (0.015, s * 0.095, -0.03), 0.075, 0.0), 0.034, 0.03)
    for rr in (-0.06, -0.02, 0.02, 0.06):
        hcap(pr, P, (-0.07, rr, 0.0), hang(P, (-0.09, rr, -0.03), 0.08, 0.0), 0.042, 0.036)


@overlay("hair_long_wavy", strands=True)
def _h_long_wavy(pr, P):
    for (m, e) in _long_base(pr, P, 0.047, 0.2):
        m, e = np.asarray(m), np.asarray(e)
        for t in (0.25, 0.55, 0.85):
            p = m + (e - m) * t
            hsph(pr, P, tuple(p + np.array([0.0, 0.012 * math.sin(t * 9.0), 0.0])), 0.036)


@overlay("hair_long_curly", strands=True)
def _h_long_curly(pr, P):
    for (m, e) in _long_base(pr, P, 0.05, 0.18):
        m, e = np.asarray(m), np.asarray(e)
        for t in (0.15, 0.4, 0.65, 0.9):
            p = m + (e - m) * t
            hsph(pr, P, tuple(p + np.array([0.0, 0.01 * (1 if t > 0.5 else -1), 0.0])), 0.042)
    _bumps(pr, P, 80, (-0.01, 0.0, 0.0), (0.115, 0.115, 0.12), 0.032,
           lambda f, r, u: (u > -0.04) and _not_face(f, r, u, 0.05))


@overlay("hair_bun", strands=True)
def _h_bun(pr, P):
    shell(pr, P, 0.094, C_SLICK)
    hsph(pr, P, (-0.075, 0.0, 0.1), 0.048)
    hsph(pr, P, (-0.06, 0.0, 0.085), 0.03, sub=2)


@overlay("hair_ponytail", strands=True)
def _h_ponytail(pr, P):
    shell(pr, P, 0.094, C_SLICK)
    hsph(pr, P, (-0.098, 0.0, 0.045), 0.022, sub=2)
    a = (-0.115, 0.0, 0.045)
    m = hang(P, (-0.14, 0.0, 0.02), 0.07, 0.4)
    e = hang(P, m, 0.1, 0.1)
    hcap(pr, P, a, m, 0.032, 0.036)
    hcap(pr, P, m, e, 0.036, 0.018)


# ---------------------------------------------------------------- beards
def _beard_clip(cheek=-0.03, burns=True, chin_only=False, width=None):
    def fn(f, r, u):
        jaw = (u < cheek) & (f > -0.012) & (u > -0.24)
        if width is not None:
            jaw &= np.abs(r) < width
        if chin_only:
            return jaw
        b = (np.abs(r) > 0.052) & (u < 0.004) & (f > -0.022) & (f < 0.04) if burns else np.zeros_like(jaw)
        return jaw | b
    return clip("head", fn)


C_BEARD = _beard_clip()
C_BEARD_LOW = _beard_clip(-0.05)
C_BEARD_NOBURN = _beard_clip(-0.04, burns=False)


def _jaw(pr, P, R0, R1, cid, sub=0):
    hcap(pr, P, (0.02, 0.0, -0.04), (0.026, 0.0, -0.066), R0, R1, sub, cid, 0.01)


def _burns(pr, P, R, cid, sub=0):
    shell(pr, P, R, cid, sub)


def _mustache(pr, P, r=0.013, half=0.03, sub=0):
    hcap(pr, P, (0.084, -half, -0.047), (0.084, half, -0.047), r, r, sub)


@overlay("beard", strands=True)
def _b_short(pr, P):
    _jaw(pr, P, 0.068, 0.063, C_BEARD)
    _burns(pr, P, 0.093, C_BEARD)


@overlay("beard_stubble", strands=True, thr=0.45)
def _b_stubble(pr, P):
    _jaw(pr, P, 0.061, 0.056, C_BEARD, 1)
    _burns(pr, P, 0.089, C_BEARD, 1)


def _sparse(loc, sub, ob):
    n = _hash(np.floor(loc[:, 0] * 70).astype(np.int64), np.floor(loc[:, 1] * 70).astype(np.int64),
              np.floor(loc[:, 2] * 70).astype(np.int64))
    return np.where(n > 0.55, 0, 1), ob


@overlay("beard_sparse", strands=True, thr=0.5, post=_sparse)
def _b_sparse(pr, P):
    _jaw(pr, P, 0.064, 0.059, C_BEARD)
    _burns(pr, P, 0.09, C_BEARD)


@overlay("beard_medium", strands=True)
def _b_medium(pr, P):
    _jaw(pr, P, 0.074, 0.07, C_BEARD)
    _burns(pr, P, 0.094, C_BEARD)
    hsph(pr, P, (0.035, 0.0, -0.1), 0.055)


def _full(pr, P, r=0.08):
    _jaw(pr, P, r, r - 0.002, C_BEARD)
    _burns(pr, P, 0.095, C_BEARD)
    hsph(pr, P, (0.035, 0.0, -0.11), r - 0.015)


overlay("beard_full", strands=True)(_full)


@overlay("beard_long", strands=True)
def _b_long(pr, P):
    _full(pr, P)
    hcap(pr, P, (0.04, 0.0, -0.11), hang(P, (0.05, 0.0, -0.13), 0.08, -0.4), 0.058, 0.035)


@overlay("beard_viking", strands=True)
def _b_viking(pr, P):
    _full(pr, P, 0.086)
    e = hang(P, (0.055, 0.0, -0.14), 0.1, -0.4)
    hcap(pr, P, (0.045, 0.0, -0.11), e, 0.066, 0.045)
    for s in (-1.0, 1.0):
        a = (e[0], e[1] + s * 0.018, e[2])
        b = hang(P, a, 0.07, -0.3)
        hcap(pr, P, a, b, 0.022, 0.016)
        hsph(pr, P, hang(P, a, 0.03, -0.3), 0.022, 2)


@overlay("beard_goatee", strands=True)
def _b_goatee(pr, P):
    hsph(pr, P, (0.045, 0.0, -0.1), 0.045, cid=_beard_clip(-0.075, chin_only=True, width=0.03))


@overlay("beard_circle", strands=True)
def _b_circle(pr, P):
    _jaw(pr, P, 0.068, 0.064, _beard_clip(-0.075, chin_only=True, width=0.04))
    _mustache(pr, P)
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.08, s * 0.03, -0.05), (0.07, s * 0.036, -0.09), 0.011, 0.011)


@overlay("beard_van_dyke", strands=True)
def _b_van_dyke(pr, P):
    hcap(pr, P, (0.045, 0.0, -0.1), (0.06, 0.0, -0.145), 0.04, 0.012,
         cid=_beard_clip(-0.08, chin_only=True, width=0.03))
    _mustache(pr, P, 0.012, 0.028)


@overlay("beard_outline", strands=True)
def _b_outline(pr, P):
    _jaw(pr, P, 0.067, 0.062, C_BEARD_LOW)
    _burns(pr, P, 0.092, _beard_clip(-0.05))
    _mustache(pr, P, 0.011, 0.028)


def _fade_beard(loc, sub, ob):
    return np.where(loc[:, 2] > -0.055, 1, sub), ob


@overlay("beard_fade", strands=True, post=_fade_beard)
def _b_fade(pr, P):
    _jaw(pr, P, 0.068, 0.063, C_BEARD)
    _burns(pr, P, 0.091, C_BEARD)


@overlay("beard_mustache", strands=True)
def _b_mustache(pr, P):
    _mustache(pr, P)


@overlay("beard_mustache_thick", strands=True)
def _b_mustache_thick(pr, P):
    _mustache(pr, P, 0.018, 0.036)


@overlay("beard_handlebar", strands=True)
def _b_handlebar(pr, P):
    _mustache(pr, P, 0.014, 0.028)
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.082, s * 0.03, -0.047), (0.07, s * 0.058, -0.03), 0.012, 0.007)


@overlay("beard_boxed", strands=True)
def _b_boxed(pr, P):
    _jaw(pr, P, 0.07, 0.066, C_BEARD)
    _burns(pr, P, 0.093, C_BEARD)
    hcap(pr, P, (0.04, -0.035, -0.112), (0.04, 0.035, -0.112), 0.046, 0.046)


@overlay("beard_angular", strands=True)
def _b_angular(pr, P):
    _jaw(pr, P, 0.069, 0.064, C_BEARD)
    _burns(pr, P, 0.092, C_BEARD)
    hcap(pr, P, (0.04, 0.0, -0.1), (0.058, 0.0, -0.155), 0.045, 0.014)


@overlay("beard_messy", strands=True, thr=0.6)
def _b_messy(pr, P):
    _jaw(pr, P, 0.072, 0.067, C_BEARD)
    _burns(pr, P, 0.094, C_BEARD)
    _bumps(pr, P, 60, (0.022, 0.0, -0.06), (0.07, 0.07, 0.065), 0.016,
           lambda f, r, u: u < -0.035 and f > 0.0)


# ---------------------------------------------------------------- headwear
# Brims and crowns stay above the eyes from the front: the camera looks down,
# so anything sticking out over the forehead lands on the face on screen.
C_CAP = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [-0.004, 0.058]))


def _logo(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    logo = (f > 0.06) & (np.abs(r) < 0.024) & (u > 0.04) & (u < 0.078) & (sub == 0)
    return np.where(logo, 2, sub), ob


def _cap_crown(pr, P, R=0.104):
    shell(pr, P, R, C_CAP)
    hsph(pr, P, (-0.008, 0.0, 0.132 + (R - 0.104)), 0.016)


def _brim_curved(pr, P, sub=0):
    for fx in np.arange(0.06, 0.13, 0.01):
        half = 0.078 * math.sqrt(max(0.0, 1.0 - ((fx - 0.06) / 0.075) ** 2))
        for rr in np.arange(-half, half + 1e-6, 0.012):
            curl = 0.25 * (rr / 0.078) ** 2 * 0.03
            hsph(pr, P, (fx, rr, 0.066 - 0.06 * (fx - 0.06) - curl), 0.013, sub)


@overlay("cap", post=_logo)
def _hw_cap(pr, P):
    _cap_crown(pr, P)
    _brim_curved(pr, P)


@overlay("cap_flat", post=_logo)
def _hw_cap_flat(pr, P):
    _cap_crown(pr, P, 0.107)
    hsph(pr, P, (0.0, 0.0, 0.05), 0.09, cid=C_CAP)
    for fx in np.arange(0.06, 0.135, 0.01):
        half = 0.085 * math.sqrt(max(0.0, 1.0 - ((fx - 0.06) / 0.08) ** 2))
        for rr in np.arange(-half, half + 1e-6, 0.012):
            hsph(pr, P, (fx, rr, 0.066), 0.013, 1)


def _trucker(loc, sub, ob):
    sub, ob = _logo(loc, sub, ob)
    back = (loc[:, 0] < -0.005) & (sub == 0)
    return np.where(back, 1, sub), ob


@overlay("cap_trucker", post=_trucker)
def _hw_cap_trucker(pr, P):
    _cap_crown(pr, P, 0.106)
    hsph(pr, P, (0.02, 0.0, 0.055), 0.088, cid=C_CAP)
    _brim_curved(pr, P)


C_BEANIE = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.03, 0.1], [-0.03, -0.005, 0.03]))


def _beanie_cuff(loc, sub, ob):
    u, f = loc[:, 2], loc[:, 0]
    edge = np.interp(f, [-0.1, 0.03, 0.1], [-0.03, -0.005, 0.03])
    return np.where((u < edge + 0.03) & (sub == 0), 1, sub), ob


@overlay("beanie", post=_beanie_cuff, strands=True, thr=0.8)
def _hw_beanie(pr, P):
    shell(pr, P, 0.108, C_BEANIE)
    hsph(pr, P, (-0.015, 0.0, 0.07), 0.088, cid=C_BEANIE)


def _ring(pr, P, r0, r1, u0, u1, sub=0, n=36, rad=0.013, steps=4, back_drop=0.0, fx=-0.008,
          front_cut=0.0, front_lift=0.0):
    """A brim around the head from radius r0 (height u0) out to r1 (u1).
    [param front_cut] shortens it at the front and [param front_lift] tilts
    the front up, so it does not hide the face from the camera."""
    for i in range(n):
        a = 2.0 * math.pi * i / n
        fr = max(0.0, math.cos(a)) ** 2
        for k in range(steps):
            t = k / max(1, steps - 1)
            rr = r0 + (r1 - r0) * t * (1.0 - front_cut * fr)
            uu = u0 + (u1 - u0) * t - back_drop * max(0.0, -math.cos(a)) * t + front_lift * fr
            hsph(pr, P, (fx + rr * math.cos(a), rr * math.sin(a), uu), rad, sub)


def _band(lo, hi):
    def post(loc, sub, ob):
        u = loc[:, 2]
        crown = np.hypot(loc[:, 0] + 0.008, loc[:, 1]) < 0.116
        return np.where((u > lo) & (u < hi) & crown & (sub == 0), 1, sub), ob
    return post


@overlay("hat_bucket", post=_band(0.025, 0.045))
def _hw_bucket(pr, P):
    c = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [0.02, 0.062]))
    shell(pr, P, 0.11, c)
    hsph(pr, P, (-0.012, 0.0, 0.06), 0.09, cid=c)
    _ring(pr, P, 0.115, 0.165, 0.03, -0.005, n=40, steps=5, front_cut=0.7, front_lift=0.075)


@overlay("hat_wide", post=_band(0.03, 0.05))
def _hw_wide(pr, P):
    c = clip("head", lambda f, r, u: (u > np.interp(f, [-0.1, 0.1], [0.028, 0.062])) & (u < 0.15 - 0.15 * np.abs(r)))
    hcap(pr, P, (-0.012, 0.0, 0.0), (-0.012, 0.0, 0.1), 0.1, 0.09, cid=c)
    _ring(pr, P, 0.105, 0.19, 0.035, 0.04, n=48, steps=6, front_cut=0.75, front_lift=0.065)
    for i in range(48):
        a = 2.0 * math.pi * i / 48
        fr = max(0.0, math.cos(a)) ** 2
        rr = 0.105 + 0.09 * (1.0 - 0.75 * fr)
        hsph(pr, P, (-0.008 + rr * math.cos(a), rr * math.sin(a), 0.05 + 0.02 * abs(math.sin(a)) + 0.065 * fr), 0.013)


@overlay("hat_straw", post=_band(0.03, 0.048), strands=True, thr=0.62)
def _hw_straw(pr, P):
    c = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [0.028, 0.062]))
    hcap(pr, P, (-0.012, 0.0, 0.0), (-0.012, 0.0, 0.09), 0.1, 0.094, cid=c)
    _ring(pr, P, 0.105, 0.215, 0.035, 0.015, n=56, steps=7, rad=0.014, front_cut=0.75, front_lift=0.08)


C_HOOD = clip("head", lambda f, r, u: ~((f > 0.03) & (np.abs(r) < 0.072) & (u < 0.07)) & (u > -0.2))


@overlay("hood_up")
def _hw_hood(pr, P):
    shell(pr, P, 0.12, C_HOOD)
    hcap(pr, P, (-0.02, 0.0, 0.03), (-0.06, 0.0, -0.12), 0.11, 0.1, cid=C_HOOD)
    hcap(pr, P, (-0.05, 0.0, -0.08), hang(P, (-0.05, 0.0, -0.12), 0.08, 0.2), 0.095, 0.08, cid=C_HOOD)


@overlay("helmet_tactical")
def _hw_tactical(pr, P):
    c = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.0, 0.1], [-0.04, -0.01, 0.06]))
    shell(pr, P, 0.122, c)
    hsph(pr, P, (-0.012, 0.0, 0.035), 0.118, cid=c)
    for s in (-1.0, 1.0):
        hcap(pr, P, (-0.06, s * 0.118, 0.0), (0.06, s * 0.112, 0.012), 0.013, 0.013, 3)
        hcap(pr, P, (-0.005, s * 0.098, -0.02), (0.05, s * 0.05, -0.125), 0.009, 0.009, 1)
    hcap(pr, P, (0.05, -0.05, -0.125), (0.05, 0.05, -0.125), 0.009, 0.009, 1)
    hcap(pr, P, (0.1, 0.0, 0.07), (0.125, 0.0, 0.05), 0.02, 0.018, 3)


@overlay("helmet_fire")
def _hw_fire(pr, P):
    c = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [-0.015, 0.062]))
    shell(pr, P, 0.124, c)
    hsph(pr, P, (-0.012, 0.0, 0.04), 0.118, cid=c)
    _ring(pr, P, 0.12, 0.175, 0.0, -0.03, n=44, steps=5, rad=0.014, back_drop=0.06, front_cut=0.85,
          front_lift=0.11)
    hcap(pr, P, (0.09, 0.0, 0.11), (-0.1, 0.0, 0.11), 0.018, 0.018)
    hsph(pr, P, (0.11, 0.0, 0.088), 0.026, 2)


@overlay("hard_hat")
def _hw_hard_hat(pr, P):
    c = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.1], [0.0, 0.062]))
    shell(pr, P, 0.117, c)
    hsph(pr, P, (-0.012, 0.0, 0.04), 0.112, cid=c)
    hcap(pr, P, (0.1, 0.0, 0.1), (-0.1, 0.0, 0.11), 0.022, 0.022)
    _ring(pr, P, 0.115, 0.13, 0.002, 0.0, n=40, steps=2, rad=0.012, front_lift=0.07)
    for fx in np.arange(0.1, 0.13, 0.01):
        for rr in np.arange(-0.07, 0.071, 0.014):
            hsph(pr, P, (fx, rr, 0.07), 0.013)


@overlay("bandana_head")
def _hw_bandana(pr, P):
    c = clip("head", lambda f, r, u: u > np.interp(f, [-0.1, 0.03, 0.1], [-0.015, 0.0, 0.035]))
    shell(pr, P, 0.101, c)
    hsph(pr, P, (-0.1, 0.0, 0.0), 0.026)
    for s in (-1.0, 1.0):
        hcap(pr, P, (-0.11, s * 0.015, -0.005), hang(P, (-0.12, s * 0.035, -0.01), 0.06, 0.3), 0.016, 0.012)


C_BALA = clip("head", lambda f, r, u: ~((f > 0.035) & (u > -0.03) & (u < 0.022) & (np.abs(r) < 0.068)))


@overlay("balaclava")
def _hw_balaclava(pr, P):
    shell(pr, P, 0.093, C_BALA)
    hcap(pr, P, (0.02, 0.0, -0.04), (0.026, 0.0, -0.066), 0.064, 0.058, cid=C_BALA)
    hcap(pr, P, (0.0, 0.0, -0.08), (-0.01, 0.0, -0.17), 0.058, 0.056, cid=C_BALA)


# ---------------------------------------------------------------- eyes
def _lens_ring(lens_r, cx=0.032, frame=True):
    def post(loc, sub, ob):
        f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
        d = np.hypot(np.abs(r) - cx, u + 0.004)
        ring = (sub == 1) & (d > lens_r - 0.008)
        return np.where(ring & frame, 0, sub), ob
    return post


def _glasses(lens_r):
    def build(pr, P):
        c = clip("head", lambda f, r, u: f > 0.084)
        for s in (-1.0, 1.0):
            hsph(pr, P, (0.07, s * 0.032, -0.004), lens_r + 0.015, 1, c)
            hcap(pr, P, (0.084, s * 0.054, 0.0), (-0.005, s * 0.09, 0.004), 0.009, 0.009, 0)
        hsph(pr, P, (0.093, 0.0, 0.0), 0.01, 0)
    return build


overlay("glasses", post=_lens_ring(0.022))(_glasses(0.022))
overlay("sunglasses", post=_lens_ring(0.025))(_glasses(0.025))


def _visor(pr, P, rad, u0, sub=1, span=64.0, R=0.09):
    pts = []
    for i in range(15):
        a = math.radians(-span + 2.0 * span * i / 14.0)
        pts.append((-0.005 + R * math.cos(a), R * math.sin(a), u0))
    for a, b in zip(pts[:-1], pts[1:]):
        hcap(pr, P, a, b, rad, rad, sub, step=0.006)


def _visor_rim(top, bottom):
    def post(loc, sub, ob):
        u = loc[:, 2]
        return np.where((sub == 1) & ((u > top) | (u < bottom)), 0, sub), ob
    return post


@overlay("glasses_sport", post=_visor_rim(0.014, -0.03))
def _e_sport(pr, P):
    _visor(pr, P, 0.022, -0.004)
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.04, s * 0.085, 0.0), (-0.01, s * 0.092, 0.004), 0.009, 0.009, 0)


@overlay("glasses_tactical", post=_visor_rim(0.01, -0.022))
def _e_tactical(pr, P):
    _visor(pr, P, 0.024, -0.004, span=58.0)
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.04, s * 0.085, 0.0), (-0.01, s * 0.093, 0.004), 0.011, 0.011, 0)


@overlay("goggles", post=_visor_rim(0.016, -0.03))
def _e_goggles(pr, P):
    _visor(pr, P, 0.028, -0.002, span=60.0, R=0.093)
    _ring(pr, P, 0.1, 0.1, 0.004, 0.004, sub=2, n=32, steps=1, rad=0.011)


# ---------------------------------------------------------------- face
def _dots(loc, sub, ob):
    f, r, u = loc[:, 0], loc[:, 1], loc[:, 2]
    d = np.hypot(np.mod(r * 60.0, 1.0) - 0.5, np.mod(u * 60.0, 1.0) - 0.5)
    return np.where((d < 0.22) & (sub == 0), 1, sub), ob


@overlay("mask_bandana", post=_dots)
def _f_bandana(pr, P):
    c = clip("head", lambda f, r, u: (f > -0.01) & (u < -0.012))
    hcap(pr, P, (0.02, 0.0, -0.035), (0.026, 0.0, -0.07), 0.072, 0.066, cid=c)
    hsph(pr, P, (0.06, 0.0, -0.02), 0.04, cid=clip("head", lambda f, r, u: (f > 0.06) & (u < -0.012)))
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.05, s * 0.05, -0.12), (0.075, 0.0, -0.19), 0.03, 0.012)
    hcap(pr, P, (0.06, -0.04, -0.12), (0.06, 0.04, -0.12), 0.035, 0.035)


C_CUP = clip("head", lambda f, r, u: f > 0.058)


@overlay("mask_dust")
def _f_dust(pr, P):
    hsph(pr, P, (0.055, 0.0, -0.058), 0.05, 0, C_CUP)
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.07, s * 0.045, -0.045), (-0.04, s * 0.09, -0.005), 0.008, 0.008, 1)


@overlay("respirator")
def _f_respirator(pr, P):
    hsph(pr, P, (0.058, 0.0, -0.062), 0.05, 0, C_CUP)
    for s in (-1.0, 1.0):
        hcap(pr, P, (0.09, s * 0.035, -0.08), (0.115, s * 0.058, -0.088), 0.024, 0.024, 1)
        hcap(pr, P, (0.07, s * 0.045, -0.04), (-0.04, s * 0.09, 0.0), 0.009, 0.009, 2)


@overlay("face_shield")
def _f_shield(pr, P):
    for k in range(13):
        _visor(pr, P, 0.016, 0.055 - 0.014 * k, sub=1, span=72.0, R=0.112)
    _ring(pr, P, 0.105, 0.105, 0.07, 0.07, sub=0, n=36, steps=1, rad=0.014)


# ---------------------------------------------------------------- jewellery (head)
@overlay("earrings")
def _j_earrings(pr, P):
    for s in (-1.0, 1.0):
        hsph(pr, P, (-0.005, s * 0.086, -0.03), 0.012, 3)


@overlay("piercing")
def _j_piercing(pr, P):
    hsph(pr, P, (0.094, 0.014, -0.032), 0.01, 3)
    hsph(pr, P, (0.074, 0.055, 0.028), 0.009, 3)


# ---------------------------------------------------------------- torso gear (per sex)
BUILD = None      # set by gen_characters (body build per sex)


def _sh(P):
    return BUILD[P.sex]


def neck_pt(P, z=0.43):
    return P.torso.pt((0.0, 0.0, z))


def _torus(pr, P, z, R, r, sub=0, n=28, fx=0.0, squash=1.0):
    for i in range(n):
        a = 2.0 * math.pi * i / n
        tsph(pr, P, (fx + R * math.cos(a), R * math.sin(a) * squash, z), r, sub)


@overlay("scarf_simple", kind="torso", frame="torso")
def _n_scarf(pr, P):
    _torus(pr, P, 0.425, 0.058, 0.03)
    tcap(pr, P, (0.07, 0.0, 0.42), (0.105, 0.0, 0.33), 0.034, 0.01)


@overlay("bandana_neck", kind="torso", frame="torso", post=lambda loc, s, o: _dots(loc[:, [0, 1, 2]], s, o))
def _n_bandana(pr, P):
    _torus(pr, P, 0.425, 0.058, 0.03)
    tcap(pr, P, (0.07, 0.0, 0.42), (0.11, 0.0, 0.31), 0.04, 0.01)


def _checker(loc, sub, ob):
    c = (np.floor(loc[:, 0] * 70) + np.floor(loc[:, 1] * 70) + np.floor(loc[:, 2] * 70)) % 2
    return np.where((c == 1) & (sub == 0), 1, sub), ob


@overlay("shemagh", kind="torso", frame="torso", post=_checker)
def _n_shemagh(pr, P):
    _torus(pr, P, 0.415, 0.07, 0.042)
    _torus(pr, P, 0.455, 0.06, 0.034)
    tcap(pr, P, (0.08, 0.0, 0.41), (0.125, 0.0, 0.28), 0.05, 0.012)
    tcap(pr, P, (-0.06, 0.0, 0.42), (-0.1, 0.0, 0.3), 0.045, 0.012)


def _stripes_z(loc, sub, ob):
    z = loc[:, 2]
    return np.where((np.mod(z * 30.0, 1.0) < 0.35) & (z < 0.39) & (sub == 0), 1, sub), ob


@overlay("scarf_long", kind="torso", frame="torso", post=_stripes_z)
def _n_scarf_long(pr, P):
    _torus(pr, P, 0.425, 0.064, 0.034)
    tcap(pr, P, (0.075, 0.03, 0.41), (0.112, 0.05, 0.2), 0.03, 0.027)
    tcap(pr, P, (0.075, -0.01, 0.41), (0.118, -0.005, 0.24), 0.028, 0.026)


@overlay("neck_gaiter", kind="torso", frame="torso")
def _n_gaiter(pr, P):
    a = P.torso.pt((0.0, 0.0, 0.415))
    b = P.hc.pt((0.02, 0.0, -0.1))
    r = _sh(P)["neck_r"][0] + 0.013
    pr.capsule(a, b, r + 0.006, r, 0, B_TORSO, 1, 0, 0.011)


@overlay("chain", kind="torso", frame="torso")
def _j_chain(pr, P):
    _torus(pr, P, 0.42, 0.06, 0.009, 3, n=40, fx=0.012)
    tcap(pr, P, (0.07, 0.0, 0.415), (0.1, 0.0, 0.36), 0.009, 0.009, 3)
    tsph(pr, P, (0.104, 0.0, 0.35), 0.015, 3)


@overlay("dog_tags", kind="torso", frame="torso")
def _j_tags(pr, P):
    _torus(pr, P, 0.42, 0.06, 0.009, 3, n=40, fx=0.012)
    tcap(pr, P, (0.07, 0.0, 0.415), (0.1, 0.0, 0.35), 0.009, 0.009, 3)
    tcap(pr, P, (0.106, -0.008, 0.335), (0.106, -0.008, 0.315), 0.013, 0.013, 3)
    tcap(pr, P, (0.11, 0.01, 0.33), (0.11, 0.01, 0.31), 0.013, 0.013, 3)


def torso_caps(bd, dz=0.018):
    """The torso as a stack of horizontal capsules, torso-local:
    [((f, -y, z), (f, y, z), radius)]. bd["torso"] holds keyframes
    (z, half width, depth radius, forward offset) from the waist up to the
    neck; they are interpolated every dz metres so the outline and the
    shading stay smooth (v0.7.2, matching the user's reference body)."""
    keys = bd["torso"]
    out = []
    z = keys[0][0]
    while z <= keys[-1][0] + 1e-9:
        for (z0, w0, r0, f0), (z1, w1, r1, f1) in zip(keys, keys[1:]):
            if z0 <= z <= z1 + 1e-9:
                k = (z - z0) / (z1 - z0)
                k = k * k * (3.0 - 2.0 * k)
                w, r, f = w0 + (w1 - w0) * k, r0 + (r1 - r0) * k, f0 + (f1 - f0) * k
                break
        y = max(w - r, 0.0)
        out.append(((f, -y, z), (f, y, z), r))
        z += dz
    return out


def _torso_shell(pr, P, t, sub=0, cid=0, z_top=True, bust=True):
    bd = _sh(P)
    for a, b, r in torso_caps(bd):
        tcap(pr, P, a, b, r + t, r + t, sub, cid)
    if bust and bd["bust"] is not None:
        (bf, br, bu), brad = bd["bust"]
        for s in (-1.0, 1.0):
            tsph(pr, P, (bf, s * br, bu), brad + t, sub, cid)


def _vest_clip(z_lo=0.02, open_neck=0.07):
    def fn(f, r, z):
        neck = (z > 0.39) & (np.abs(r) < open_neck)
        return (z > z_lo) & ~neck
    return clip("torso", fn)


C_VEST = _vest_clip()


def _zip(loc, sub, ob):
    f, r, z = loc[:, 0], loc[:, 1], loc[:, 2]
    q = np.mod(z * 32.0, 1.0) < 0.14
    ob = np.where(q & (sub == 0), np.maximum(ob - 1, 0), ob)
    return np.where((np.abs(r) < 0.007) & (f > 0.0) & (sub == 0), 1, sub), ob


@overlay("vest_light", kind="torso", frame="torso", post=_zip, printable=True)
def _v_light(pr, P):
    _torso_shell(pr, P, 0.022, 0, C_VEST)


@overlay("vest_tactical", kind="torso", frame="torso", printable=True)
def _v_tactical(pr, P):
    _torso_shell(pr, P, 0.03, 0, C_VEST)
    bd = _sh(P)
    front = (bd["chest_r"] + 0.03 + 0.01)
    for rr in (-0.06, 0.0, 0.06):
        tcap(pr, P, (front, rr, 0.12), (front, rr, 0.2), 0.026, 0.026, 1)
    for s in (-1.0, 1.0):
        tcap(pr, P, (0.03, s * 0.09, 0.44), (-0.03, s * 0.09, 0.44), 0.02, 0.02, 0)
        tsph(pr, P, (0.02, s * 0.11, 0.08), 0.03, 1)


def _label(loc, sub, ob):
    f, r, z = loc[:, 0], loc[:, 1], loc[:, 2]
    return np.where((np.abs(z - 0.3) < 0.022) & (f > 0.04) & (np.abs(r) < 0.08) & (sub == 0), 2, sub), ob


@overlay("vest_ballistic", kind="torso", frame="torso", post=_label, printable=True)
def _v_ballistic(pr, P):
    _torso_shell(pr, P, 0.036, 0, C_VEST)
    for s in (-1.0, 1.0):
        tcap(pr, P, (0.03, s * 0.085, 0.45), (-0.03, s * 0.085, 0.45), 0.024, 0.024, 0)


@overlay("bandolier", kind="torso", frame="torso")
def _v_bandolier(pr, P):
    bd = _sh(P)
    sh = bd["sh_half"]
    out = 0.02
    fr = bd["chest_r"] + out
    front = [(0.02, sh - 0.01, 0.45), (fr * 0.8, 0.05, 0.33), (fr, -0.02, 0.22), (fr * 0.9, -0.08, 0.1),
             (0.04, -bd["waist_r"][1] - 0.05, 0.0)]
    back = [(-0.04, sh - 0.01, 0.44), (-fr * 0.85, 0.04, 0.3), (-fr * 0.9, -0.04, 0.16), (-0.04, -bd["waist_r"][1] - 0.05, 0.0)]
    for path in (front, back):
        for a, b in zip(path[:-1], path[1:]):
            tcap(pr, P, a, b, 0.022, 0.022, 0)
    for a, b in zip(front[:-1], front[1:]):
        for t in (0.25, 0.75):
            p = np.asarray(a) + (np.asarray(b) - np.asarray(a)) * t
            tsph(pr, P, tuple(p + np.array([0.018, 0.0, 0.0])), 0.013, 2)


@overlay("chest_rig", kind="torso", frame="torso", printable=True)
def _v_chest_rig(pr, P):
    bd = _sh(P)
    fr = bd["chest_r"] + 0.03
    for rr in (-0.07, -0.024, 0.024, 0.07):
        tcap(pr, P, (fr, rr, 0.16), (fr, rr, 0.25), 0.026, 0.026, 0)
    tcap(pr, P, (fr - 0.01, -0.09, 0.27), (fr - 0.01, 0.09, 0.27), 0.016, 0.016, 1)
    for s in (-1.0, 1.0):
        tcap(pr, P, (fr - 0.02, s * 0.075, 0.28), (0.03, s * 0.09, 0.45), 0.014, 0.014, 1)
        tcap(pr, P, (0.03, s * 0.09, 0.45), (-0.09, s * 0.08, 0.33), 0.014, 0.014, 1)
        tcap(pr, P, (fr - 0.02, s * 0.09, 0.16), (0.0, s * (bd["waist_r"][0] + 0.07), 0.15), 0.012, 0.012, 1)


def _hivis(loc, sub, ob):
    f, r, z = loc[:, 0], loc[:, 1], loc[:, 2]
    band = (np.abs(z - 0.12) < 0.016) | (np.abs(z - 0.2) < 0.016)
    braces = (np.abs(np.abs(r) - 0.06) < 0.016) & (z > 0.2)
    return np.where((band | braces) & (sub == 0), 1, sub), ob


@overlay("vest_hivis", kind="torso", frame="torso", post=_hivis, printable=True)
def _v_hivis(pr, P):
    _torso_shell(pr, P, 0.018, 0, C_VEST)


@overlay("belt_tactical", kind="torso", frame="pelvis")
def _b_belt(pr, P):
    bd = _sh(P)
    ry = bd["pel_half"] + bd["pel_r"] + 0.008
    rx = bd["pel_r"] + 0.012
    for i in range(36):
        a = 2.0 * math.pi * i / 36
        pr.sphere(P.pelvis.pt((0.008 + rx * math.cos(a), ry * math.sin(a), 0.1)), 0.02, 0, B_PELVIS, 1, 0)
    for s in (-1.0, 1.0):
        pr.capsule(P.pelvis.pt((0.02, s * (ry + 0.012), 0.09)), P.pelvis.pt((-0.03, s * (ry + 0.012), 0.09)),
                   0.03, 0.03, 1, B_PELVIS, 1, 0, 0.011)
    pr.sphere(P.pelvis.pt((rx + 0.016, 0.0, 0.1)), 0.018, 3, B_PELVIS, 1, 0)


@overlay("backpack", kind="torso", frame="torso")
def _bp(pr, P):
    k = _sh(P)["sh_half"] / 0.125
    for s in (-1.0, 1.0):
        tcap(pr, P, (-0.178, s * 0.062 * k, 0.11), (-0.17, s * 0.064 * k, 0.34), 0.074, 0.07)
    tcap(pr, P, (-0.16, -0.075 * k, 0.36), (-0.16, 0.075 * k, 0.36), 0.05, 0.05)
    tcap(pr, P, (-0.24, -0.05, 0.16), (-0.24, 0.05, 0.16), 0.045, 0.045)
    for s in (-1.0, 1.0):
        pts = [(-0.12, s * 0.095 * k, 0.37), (-0.03, s * 0.1 * k, 0.45), (0.06, s * 0.1 * k, 0.42),
               (0.118, s * 0.098 * k, 0.3), (0.105, s * 0.105 * k, 0.14)]
        for a, b in zip(pts[:-1], pts[1:]):
            pr.capsule(P.torso.pt(a), P.torso.pt(b), 0.017, 0.017, 1, B_TORSO, 1, 0, 0.008)
