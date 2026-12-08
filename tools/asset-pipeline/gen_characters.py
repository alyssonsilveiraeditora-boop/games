#!/usr/bin/env python3
"""DEAD CITY - character body sheets, overlays, hand-grip data and weapon sprites.

Implements docs/game/asset-contract.md section 1 (projection, screen directions
d0..d7) and section 3 (characters, overlays, hands & weapons). Deterministic:
there is no RNG state; every "random" value is an integer hash of fixed inputs.

Technique
---------
A 3D "puppet" (capsule skeleton; 2-bone IK for arms and legs) is posed per
frame and ray-cast through the contract's affine projection

    sx = 32 (x - y),   sy = 16 (x + y) - 32 z      (view direction (1,1,1))

Every bone is a sweep of spheres; the front-most sphere per pixel wins a
z-test that records its part id. Normals give Lambert light from the upper
left, quantised to 5 shade bands. Overlays (hair, beard, cap, backpack) are
ray-cast in the same pass and kept only where they beat the body's depth.

Body pixel encoding (contract 3.2): R = shade, G = part_id*16+8,
B = low-frequency dirt/gore noise fixed to the body surface, A = 0/255.
Overlays: R=G=B grey shade, A = 0/255.

Contract fit: the stand frame leaves 5 px below the anchor and the ground
frame 16 px. Rather than clip, each (anim, direction) is rendered with a
spread factor k <= 1 that compresses foot/pelvis travel (stride) until the
whole silhouette fits; fall frames may also twist the body about the pelvis.
Chosen factors are printed with --verbose.

Outputs
  assets/sprites/characters/ body_stand.png body_ground.png characters.json
      hair_{short,long,curly,buzz}_{stand,ground}.png beard_{stand,ground}.png
      cap_{stand,ground}.png backpack_stand.png
  assets/sprites/weapons/    <name>.png weapons.json

Usage: python3 tools/asset-pipeline/gen_characters.py [--verbose]
"""
from __future__ import annotations

import argparse
import json
import math
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CHAR_DIR = os.path.join(ROOT, "assets", "sprites", "characters")
WPN_DIR = os.path.join(ROOT, "assets", "sprites", "weapons")

# --------------------------------------------------------------------------
# Contract constants (asset-contract.md section 3.1)
# --------------------------------------------------------------------------
STAND_FRAME = (48, 72)
STAND_ANCHOR = (24, 66)
GROUND_FRAME = (96, 72)
GROUND_ANCHOR = (48, 56)
N_DIRS = 8

# (name, frame count, fps) in column order
STAND_ANIMS = [("idle", 1, 1), ("walk", 6, 8), ("sneak", 4, 6), ("attack", 4, 10),
               ("aim", 2, 8), ("reload", 2, 3), ("push", 3, 10), ("hit", 2, 8),
               ("dodge", 2, 8), ("zwalk", 6, 6), ("zattack", 4, 8)]
GROUND_ANIMS = [("fall", 4, 6), ("crawl", 4, 5)]

OVERLAYS = ["hair_short", "hair_long", "hair_curly", "hair_buzz", "beard", "cap", "backpack"]
GROUND_OVERLAYS = ["hair_short", "hair_long", "hair_curly", "hair_buzz", "beard", "cap", "backpack"]  # backpack_ground: extra, not in contract 3.3

# part ids (contract 3.2)
P_HEAD, P_FACE, P_TORSO, P_UARM, P_FARM, P_HAND = 1, 2, 3, 4, 5, 6
P_HIPS, P_THIGH, P_SHIN, P_FOOT, P_OUTLINE = 7, 8, 9, 10, 11

# shading
R_LEVELS = np.array([60, 100, 144, 192, 238], dtype=np.int32)    # body R per band
OV_LEVELS = np.array([52, 92, 136, 184, 232], dtype=np.int32)    # overlay grey per band
R_OUTLINE = 96
OV_OUTLINE = 34
VIEW = np.array([1.0, 1.0, 1.0]) / math.sqrt(3.0)    # towards the camera
LIGHT = np.array([0.15, 0.7, 1.0]) / np.linalg.norm([0.15, 0.7, 1.0])  # upper-left
PX_X = 32.0 * math.sqrt(2.0)        # sphere half-width on screen per metre radius
PX_Y = math.sqrt(16.0 ** 2 * 2 + 32.0 ** 2)   # sphere half-height per metre radius

# skeleton dimensions (metres; widths slimmed ~15% because the contract's
# horizontal scale (45 px/m) is larger than its vertical scale (32 px/m))
L_UARM, L_FARM = 0.28, 0.25
L_THIGH, L_SHIN = 0.43, 0.42
ANKLE_H = 0.08
SHOULDER_X = 0.145
HIP_X = 0.082

# bone ids and groups
(B_PELVIS, B_TORSO, B_NECK, B_HEAD, B_UARM_R, B_FARM_R, B_HAND_R, B_UARM_L, B_FARM_L,
 B_HAND_L, B_THIGH_R, B_SHIN_R, B_FOOT_R, B_THIGH_L, B_SHIN_L, B_FOOT_L) = range(16)
G_TORSO, G_HEAD, G_ARM_R, G_ARM_L, G_LEG_R, G_LEG_L, G_OVER = range(7)
BONE_GROUP = [G_TORSO, G_TORSO, G_HEAD, G_HEAD, G_ARM_R, G_ARM_R, G_ARM_R, G_ARM_L, G_ARM_L,
              G_ARM_L, G_LEG_R, G_LEG_R, G_LEG_R, G_LEG_L, G_LEG_L, G_LEG_L]


# --------------------------------------------------------------------------
# Math helpers
# --------------------------------------------------------------------------
def nrm(v):
    v = np.asarray(v, dtype=float)
    n = float(np.linalg.norm(v))
    return v / n if n > 1e-9 else v


def project(p):
    """World point -> screen offset from the world origin (contract section 1)."""
    p = np.asarray(p, dtype=float)
    return np.array([32.0 * (p[0] - p[1]), 16.0 * (p[0] + p[1]) - 32.0 * p[2]])


def rot(yaw=0.0, pitch=0.0, roll=0.0):
    """Local rotation in (fwd, right, up) coordinates; columns are the new axes.
    yaw > 0 turns right, pitch > 0 leans forward, roll > 0 leans right (degrees)."""
    y, p, r = (math.radians(a) for a in (yaw, pitch, roll))
    cy, sy, cp, sp, cr, sr = math.cos(y), math.sin(y), math.cos(p), math.sin(p), math.cos(r), math.sin(r)
    ym = np.array([[cy, -sy, 0.0], [sy, cy, 0.0], [0.0, 0.0, 1.0]])
    pm = np.array([[cp, 0.0, sp], [0.0, 1.0, 0.0], [-sp, 0.0, cp]])
    rm = np.array([[1.0, 0.0, 0.0], [0.0, cr, sr], [0.0, -sr, cr]])
    return ym @ pm @ rm


class Frame:
    """Origin + axes (columns fwd, right, up) in world space."""
    __slots__ = ("o", "A")

    def __init__(self, o, A):
        self.o = np.asarray(o, dtype=float)
        self.A = np.asarray(A, dtype=float)

    def pt(self, v):
        return self.o + self.A @ np.asarray(v, dtype=float)

    def vec(self, v):
        return self.A @ np.asarray(v, dtype=float)

    def child(self, off=(0.0, 0.0, 0.0), yaw=0.0, pitch=0.0, roll=0.0):
        return Frame(self.pt(off), self.A @ rot(yaw, pitch, roll))

    @property
    def fwd(self):
        return self.A[:, 0]

    @property
    def up(self):
        return self.A[:, 2]


def dir_vectors(d):
    """Contract section 1: world facing for screen direction d, and the
    character's right-hand side (so that d2 shows the right hand on screen-left)."""
    phi = math.radians(45.0 * d)
    wx = math.cos(phi) / 64.0 + math.sin(phi) / 32.0
    wy = math.sin(phi) / 32.0 - math.cos(phi) / 64.0
    f = nrm([wx, wy, 0.0])
    return f, np.array([-f[1], f[0], 0.0])


def seg_frame(a, b, ref_fwd):
    up = nrm(np.asarray(b) - np.asarray(a))
    f = ref_fwd - np.dot(ref_fwd, up) * up
    if np.linalg.norm(f) < 1e-4:
        f = np.array([0.0, 0.0, 1.0]) - up[2] * up
    f = nrm(f)
    return Frame(a, np.column_stack([f, np.cross(up, f), up]))


def ik2(a, t, l1, l2, pole):
    """Two-bone IK: returns (middle joint, end joint)."""
    v = t - a
    dist = float(np.linalg.norm(v))
    u = v / dist if dist > 1e-9 else np.array([0.0, 0.0, -1.0])
    dist = min(max(dist, abs(l1 - l2) + 1e-3), l1 + l2 - 1e-4)
    x = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
    h = math.sqrt(max(l1 * l1 - x * x, 0.0))
    p = pole - np.dot(pole, u) * u
    if np.linalg.norm(p) < 1e-6:
        p = np.array([0.0, 0.0, -1.0]) - u[2] * u
    p = nrm(p)
    return a + u * x + p * h, a + u * dist


def hash01(*ints):
    """Deterministic integer hash -> float in [0, 1). Works on numpy int arrays."""
    h = np.uint64(0x9E3779B97F4A7C15)
    for k, v in enumerate(ints):
        v = np.asarray(v).astype(np.int64).astype(np.uint64)
        h = h ^ (v * np.uint64(0x85EBCA77C2B2AE63 + 2 * k + 1))
        h = (h ^ (h >> np.uint64(29))) * np.uint64(0xBF58476D1CE4E5B9)
        h = h ^ (h >> np.uint64(32))
    return (h & np.uint64(0xFFFFFF)).astype(np.float64) / float(0x1000000)


def vnoise3(p, seed):
    """Smooth 3D value noise in [0,1], p (M,3)."""
    i = np.floor(p).astype(np.int64)
    f = p - i
    w = f * f * (3.0 - 2.0 * f)
    out = np.zeros(p.shape[0])
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                h = hash01(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz, np.full(len(p), seed))
                wx = w[:, 0] if dx else 1.0 - w[:, 0]
                wy = w[:, 1] if dy else 1.0 - w[:, 1]
                wz = w[:, 2] if dz else 1.0 - w[:, 2]
                out += h * wx * wy * wz
    return out


# --------------------------------------------------------------------------
# Primitive list (spheres; capsules are sphere sweeps)
# --------------------------------------------------------------------------
class Prims:
    def __init__(self):
        self.c, self.r, self.part, self.layer, self.bone, self.clip = [], [], [], [], [], []

    def sphere(self, c, r, part, bone, layer=0, clip=0):
        self.c.append(np.asarray(c, dtype=float))
        self.r.append(float(r))
        self.part.append(part)
        self.layer.append(layer)
        self.bone.append(bone)
        self.clip.append(clip)

    def capsule(self, a, b, ra, rb, part, bone, layer=0, clip=0, step=0.011):
        a = np.asarray(a, dtype=float)
        b = np.asarray(b, dtype=float)
        n = max(2, int(math.ceil(np.linalg.norm(b - a) / step)) + 1)
        for t in np.linspace(0.0, 1.0, n):
            self.sphere(a + (b - a) * t, ra + (rb - ra) * t, part, bone, layer, clip)

    def arrays(self):
        return (np.array(self.c), np.array(self.r), np.array(self.part, dtype=np.int32),
                np.array(self.layer, dtype=np.int32), np.array(self.bone, dtype=np.int32),
                np.array(self.clip, dtype=np.int32))


# --------------------------------------------------------------------------
# Head-local clip predicates for overlay shells (f, r, u relative to head centre)
# --------------------------------------------------------------------------
def _line(f, fp):
    return np.interp(f, [-0.06, -0.02, 0.02, 0.05, 0.07], fp)


def clip_short(f, r, u):
    side_burn = (np.abs(r) > 0.06) & (f > -0.012) & (f < 0.035) & (u > -0.03)
    return (u > _line(f, [-0.075, -0.035, 0.012, 0.045, 0.05])) | side_burn


def clip_long(f, r, u):
    face = (f > 0.015) & (u < 0.048) & (np.abs(r) < 0.074)
    return ~face & (u > -0.16)


def clip_curly(f, r, u):
    return u > _line(f, [-0.065, -0.025, 0.018, 0.04, 0.046])


def clip_buzz(f, r, u):
    side_burn = (np.abs(r) > 0.06) & (f > -0.01) & (f < 0.03) & (u > -0.022)
    return (u > _line(f, [-0.065, -0.025, 0.016, 0.052, 0.058])) | side_burn


def clip_beard(f, r, u):
    jaw = (u < -0.03) & (f > -0.012) & (u > -0.16)
    burns = (np.abs(r) > 0.052) & (u < 0.004) & (f > -0.022) & (f < 0.04)
    return jaw | burns


def clip_cap(f, r, u):
    return u > np.interp(f, [-0.1, 0.1], [-0.004, 0.03])


CLIPS = {1: clip_short, 2: clip_long, 3: clip_curly, 4: clip_buzz, 5: clip_beard, 6: clip_cap}


# --------------------------------------------------------------------------
# Puppet construction
# --------------------------------------------------------------------------
def base_pose():
    return {
        "pelvis": (0.0, 0.0, 0.915), "prot": (0.0, 0.0, 0.0), "spine": (0.0, 3.0, 0.0),
        "neck": (0.0, -3.0, 0.0), "neck_fwd": 0.0,
        "feet": {"R": {"p": (-0.01, 0.105), "lift": 0.0, "pitch": 0.0},
                 "L": {"p": (0.02, 0.105), "lift": 0.0, "pitch": 0.0}},
        "hands": {"R": {"p": (0.03, 0.045, -0.55), "mode": "t"},
                  "L": {"p": (0.02, 0.045, -0.55), "mode": "t"}},
        "wdir": None, "wmode": "t", "droop": 0.0, "mouth": 0, "lying": False,
    }


def make_pose(**kw):
    p = base_pose()
    for key, val in kw.items():
        if key in ("feet", "hands"):
            for side, spec in val.items():
                merged = dict(p[key][side])
                merged.update(spec)
                p[key][side] = merged
        else:
            p[key] = val
    return p


class Puppet:
    """Posed skeleton + primitives for one frame."""

    def __init__(self, pose, d, k=1.0, twist=0.0):
        f, r = dir_vectors(d)
        body = Frame([0.0, 0.0, 0.0], np.column_stack([f, r, [0.0, 0.0, 1.0]]) @ rot(twist))
        self.body = body
        self.pose = pose
        pr = Prims()
        bones = [None] * 16

        pf, prr, pu = pose["pelvis"]
        pelvis = body.child((pf * k, prr * k, pu), *pose["prot"])
        torso = pelvis.child((0.0, 0.0, 0.10), *pose["spine"])
        neck = torso.child((pose["neck_fwd"], 0.0, 0.435), *pose["neck"])
        hc = neck.child((0.012, 0.0, 0.152))
        self.pelvis, self.torso, self.neck, self.hc = pelvis, torso, neck, hc
        bones[B_PELVIS], bones[B_TORSO], bones[B_NECK], bones[B_HEAD] = pelvis, torso, neck, hc

        # --- torso (part 3) and hips (part 7)
        pr.capsule(torso.pt((-0.012, -0.125, 0.388)), torso.pt((-0.012, 0.125, 0.388)), 0.054, 0.054, P_TORSO, B_TORSO)
        pr.capsule(torso.pt((0.01, -0.062, 0.27)), torso.pt((0.01, 0.062, 0.27)), 0.098, 0.098, P_TORSO, B_TORSO)
        pr.capsule(torso.pt((0.0, -0.1, 0.335)), torso.pt((0.0, 0.1, 0.335)), 0.078, 0.078, P_TORSO, B_TORSO)
        for s in (-1.0, 1.0):
            pr.capsule(torso.pt((0.0, s * 0.058, 0.24)), torso.pt((0.008, s * 0.056, 0.03)), 0.088, 0.084, P_TORSO, B_TORSO)
        pr.capsule(pelvis.pt((0.0, -0.066, 0.03)), pelvis.pt((0.0, 0.066, 0.03)), 0.094, 0.094, P_HIPS, B_PELVIS)
        pr.sphere(pelvis.pt((0.012, 0.0, 0.075)), 0.086, P_HIPS, B_PELVIS)

        # --- neck + head (part 1)
        pr.capsule(neck.pt((0.0, 0.0, -0.03)), neck.pt((0.012, 0.0, 0.09)), 0.049, 0.043, P_HEAD, B_NECK)
        pr.capsule(hc.pt((-0.006, 0.0, -0.01)), hc.pt((-0.01, 0.0, 0.026)), 0.084, 0.084, P_HEAD, B_HEAD)
        pr.capsule(hc.pt((0.02, 0.0, -0.04)), hc.pt((0.026, 0.0, -0.066)), 0.058, 0.052, P_HEAD, B_HEAD)
        pr.sphere(hc.pt((0.082, 0.0, -0.02)), 0.02, P_HEAD, B_HEAD)
        for s in (-1.0, 1.0):
            pr.sphere(hc.pt((-0.012, s * 0.079, -0.008)), 0.019, P_HEAD, B_HEAD)

        # --- arms
        self.grip = None
        self.wdir = None
        self.hand_r_prims = (0, 0)
        for side_name, s in (("R", 1.0), ("L", -1.0)):
            spec = pose["hands"][side_name]
            shoulder = torso.pt((-0.012, s * SHOULDER_X, 0.385))
            hp = spec["p"]
            if spec.get("mode", "t") == "t":
                target = shoulder + torso.vec((hp[0], s * hp[1], hp[2]))
            else:
                target = body.pt((hp[0] * k, s * hp[1], hp[2]))
            pole_spec = spec.get("pole", (-0.5, 0.5, -0.35))
            pole_frame = body if spec.get("pole_mode", "t") == "w" else torso
            pole = pole_frame.vec((pole_spec[0], s * pole_spec[1], pole_spec[2]))
            wrist_t = target - 0.04 * nrm(target - shoulder)
            for _ in range(3):
                elbow, wrist = ik2(shoulder, wrist_t, L_UARM, L_FARM, pole)
                fdir = nrm(wrist - elbow)
                wrist_t = target - 0.04 * fdir
            elbow, wrist = ik2(shoulder, wrist_t, L_UARM, L_FARM, pole)
            fdir = nrm(wrist - elbow)
            hdir = fdir.copy()
            if side_name == "R":
                wd = pose["wdir"]
                if wd is None:            # carried: forward-down ~60 deg, mild swing
                    wvec = nrm(0.55 * torso.fwd - np.array([0.0, 0.0, 1.0]) + 0.25 * fdir)
                else:
                    wf = body if pose["wmode"] == "b" else torso
                    wvec = nrm(wf.vec(wd))
                hdir = nrm(fdir + 0.45 * wvec)
                self.wdir = wvec
            if pose["droop"]:
                hdir = nrm(hdir - pose["droop"] * np.array([0.0, 0.0, 1.0]))
            bu, bf, bh = (B_UARM_R, B_FARM_R, B_HAND_R) if s > 0 else (B_UARM_L, B_FARM_L, B_HAND_L)
            bones[bu] = seg_frame(shoulder, elbow, torso.fwd)
            bones[bf] = seg_frame(elbow, wrist, torso.fwd)
            bones[bh] = seg_frame(wrist, wrist + hdir, torso.fwd)
            pr.sphere(shoulder + torso.vec((0.0, s * 0.008, 0.004)), 0.05, P_UARM, bu)
            pr.capsule(shoulder, elbow, 0.046, 0.039, P_UARM, bu)
            pr.capsule(elbow, wrist, 0.038, 0.03, P_FARM, bf)
            n0 = len(pr.r)
            pr.capsule(wrist + 0.008 * hdir, wrist + 0.07 * hdir, 0.034, 0.028, P_HAND, bh)
            if s > 0:
                self.hand_r_prims = (n0, len(pr.r))
                self.grip = wrist + 0.04 * hdir

        # --- legs
        for side_name, s in (("R", 1.0), ("L", -1.0)):
            spec = pose["feet"][side_name]
            fp = spec["p"]
            hip = pelvis.pt((0.0, s * HIP_X, 0.0))
            out = 0.105 + (fp[1] - 0.105) * k
            lying = len(fp) > 2
            ank_z = fp[2] if lying else ANKLE_H + spec.get("lift", 0.0)
            ankle = body.pt((fp[0] * k, s * out, ank_z))
            frot = body.A @ rot(s * 5.0 + spec.get("yaw", 0.0), -spec.get("pitch", 0.0), spec.get("roll", 0.0))
            heel_l, toe_l, mid_l = (-0.05, 0.0, -0.045), (0.135, 0.0, -0.05), (0.045, 0.0, -0.042)
            if not lying:
                ff = Frame(ankle, frot)
                low = min(ff.pt(heel_l)[2] - 0.036, ff.pt(toe_l)[2] - 0.03)
                dz = -low if spec.get("lift", 0.0) <= 0.0 else max(0.0, -low)
                ankle = ankle + np.array([0.0, 0.0, dz])
            kp = spec.get("knee", (1.0, 0.12, 0.0))
            knee, ankle2 = ik2(hip, ankle, L_THIGH, L_SHIN, pelvis.vec((kp[0], s * kp[1], kp[2])))
            ff = Frame(ankle2, frot)
            bt, bs, bfoot = (B_THIGH_R, B_SHIN_R, B_FOOT_R) if s > 0 else (B_THIGH_L, B_SHIN_L, B_FOOT_L)
            bones[bt] = seg_frame(hip, knee, pelvis.fwd)
            bones[bs] = seg_frame(knee, ankle2, pelvis.fwd)
            bones[bfoot] = Frame(ankle2, frot)
            pr.capsule(hip, knee, 0.068, 0.053, P_THIGH, bt)
            pr.capsule(knee, ankle2, 0.05, 0.037, P_SHIN, bs)
            pr.capsule(ff.pt(heel_l), ff.pt(mid_l), 0.036, 0.038, P_FOOT, bfoot)
            pr.capsule(ff.pt(mid_l), ff.pt(toe_l), 0.038, 0.03, P_FOOT, bfoot)

        self.bones = bones
        self._overlays(pr, torso, hc)
        self.prims = pr

    # ---------------------------------------------------------------- overlays
    def _overlays(self, pr, torso, hc):
        crA, crB = hc.pt((-0.006, 0.0, -0.01)), hc.pt((-0.01, 0.0, 0.026))
        L = {n: i + 1 for i, n in enumerate(OVERLAYS)}
        # short hair: clipped shell
        pr.capsule(crA, crB, 0.097, 0.097, 0, B_HEAD, L["hair_short"], 1, 0.012)
        # long hair: shell + back curtain + side locks
        pr.capsule(crA, crB, 0.099, 0.099, 0, B_HEAD, L["hair_long"], 2, 0.012)
        hang = nrm(np.array([0.0, 0.0, -1.0]) - 0.3 * torso.fwd)       # gravity, draped on the back
        for rr in (-0.066, -0.033, 0.0, 0.033, 0.066):
            a = hc.pt((-0.05, rr, 0.0))
            m = hc.pt((-0.085, rr * 1.1, -0.06))
            pr.capsule(a, m, 0.05, 0.045, 0, B_HEAD, L["hair_long"])
            pr.capsule(m, m + 0.19 * hang + torso.vec((0.0, rr * 0.25, 0.0)), 0.045, 0.032, 0, B_HEAD, L["hair_long"])
        for s in (-1.0, 1.0):
            a = hc.pt((0.012, s * 0.084, 0.0))
            pr.capsule(a, a + 0.16 * hang + hc.vec((-0.03, s * 0.01, 0.0)), 0.032, 0.026, 0, B_HEAD, L["hair_long"])
        # curly: base shell + bumps on a fibonacci sphere
        pr.capsule(crA, crB, 0.1, 0.1, 0, B_HEAD, L["hair_curly"], 3, 0.012)
        n = 150
        for i in range(n):
            y = 1.0 - 2.0 * (i + 0.5) / n
            rad = math.sqrt(1.0 - y * y)
            th = math.pi * (3.0 - math.sqrt(5.0)) * i
            v = np.array([math.cos(th) * rad, math.sin(th) * rad, y])
            loc = np.array([-0.008, 0.0, 0.008]) + v * np.array([0.104, 0.104, 0.112])
            if clip_curly(loc[0:1], loc[1:2], loc[2:3])[0] and loc[2] > -0.08:
                pr.sphere(hc.pt(loc), 0.03, 0, B_HEAD, L["hair_curly"])
        # buzz
        pr.capsule(crA, crB, 0.091, 0.091, 0, B_HEAD, L["hair_buzz"], 4, 0.012)
        # beard: jaw shell + lower cranium shell (sideburns)
        pr.capsule(hc.pt((0.02, 0.0, -0.04)), hc.pt((0.026, 0.0, -0.066)), 0.068, 0.063,
                   0, B_HEAD, L["beard"], 5, 0.01)
        pr.capsule(crA, crB, 0.093, 0.093, 0, B_HEAD, L["beard"], 5, 0.012)
        # cap: crown shell + brim + button
        pr.capsule(crA, crB, 0.104, 0.104, 0, B_HEAD, L["cap"], 6, 0.012)
        for fx in np.arange(0.06, 0.168, 0.011):
            half = 0.078 * math.sqrt(max(0.0, 1.0 - ((fx - 0.06) / 0.115) ** 2))
            for rr in np.arange(-half, half + 1e-6, 0.012):
                pr.sphere(hc.pt((fx, rr, 0.03 - 0.12 * (fx - 0.06))), 0.014, 0, B_HEAD, L["cap"])
        pr.sphere(hc.pt((-0.008, 0.0, 0.132)), 0.016, 0, B_HEAD, L["cap"])
        # backpack (torso frame): body, top flap, side pocket, straps
        lb = L["backpack"]
        for s in (-1.0, 1.0):
            pr.capsule(torso.pt((-0.178, s * 0.062, 0.11)), torso.pt((-0.17, s * 0.064, 0.34)), 0.074, 0.07,
                       0, B_TORSO, lb)
        pr.capsule(torso.pt((-0.16, -0.075, 0.36)), torso.pt((-0.16, 0.075, 0.36)), 0.05, 0.05, 0, B_TORSO, lb)
        pr.capsule(torso.pt((-0.24, -0.05, 0.16)), torso.pt((-0.24, 0.05, 0.16)), 0.045, 0.045, 0, B_TORSO, lb)
        for s in (-1.0, 1.0):
            pts = [(-0.12, s * 0.095, 0.37), (-0.03, s * 0.1, 0.45), (0.06, s * 0.1, 0.42),
                   (0.118, s * 0.098, 0.3), (0.105, s * 0.105, 0.14)]
            for a, b in zip(pts[:-1], pts[1:]):
                pr.capsule(torso.pt(a), torso.pt(b), 0.017, 0.017, 0, B_TORSO, lb, 0, 0.008)

    # ---------------------------------------------------------------- decals
    def face_decals(self):
        """(head-local point, part, R, outward normal) for the face features."""
        hc = self.hc
        dec = []
        for s in (-1.0, 1.0):
            dec.append((hc.pt((0.073, s * 0.031, -0.004)), P_FACE, 70))
        if self.pose["mouth"]:
            dec.append((hc.pt((0.08, 0.0, -0.062)), P_FACE, 36))
            dec.append((hc.pt((0.076, 0.0, -0.085)), P_FACE, 36))
        else:
            dec.append((hc.pt((0.082, 0.0, -0.068)), P_FACE, 150))
        return dec


# --------------------------------------------------------------------------
# Rasteriser
# --------------------------------------------------------------------------
def dilate4(m):
    o = m.copy()
    o[1:, :] |= m[:-1, :]
    o[:-1, :] |= m[1:, :]
    o[:, 1:] |= m[:, :-1]
    o[:, :-1] |= m[:, 1:]
    return o


def neighbours4(a, fill):
    """Return list of 4 arrays shifted so out[i][y,x] = a[neighbour of (y,x)]."""
    outs = []
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        o = np.full_like(a, fill)
        ys = slice(max(0, -dy), a.shape[0] - max(0, dy))
        yd = slice(max(0, dy), a.shape[0] - max(0, -dy))
        xs = slice(max(0, -dx), a.shape[1] - max(0, dx))
        xd = slice(max(0, dx), a.shape[1] - max(0, -dx))
        o[ys, xs] = a[yd, xd]
        outs.append(o)
    return outs


def raster(pup, frame_size, anchor):
    """Ray-cast the puppet. Returns per-frame images and hand info."""
    C, RAD, PART, LAYER, BONE, CLIP = pup.prims.arrays()
    C = C.copy()
    C[:, 2] = np.maximum(C[:, 2], RAD * 0.85)        # never below the ground
    cs = np.stack([32.0 * (C[:, 0] - C[:, 1]), 16.0 * (C[:, 0] + C[:, 1]) - 32.0 * C[:, 2]], 1)
    umin = int(math.floor(np.min(cs[:, 0] - RAD * PX_X))) - 3
    umax = int(math.ceil(np.max(cs[:, 0] + RAD * PX_X))) + 3
    vmin = int(math.floor(np.min(cs[:, 1] - RAD * PX_Y))) - 3
    vmax = int(math.ceil(np.max(cs[:, 1] + RAD * PX_Y))) + 3
    nx, ny = umax - umin + 1, vmax - vmin + 1
    uu, vv = np.meshgrid(np.arange(umin, umax + 1, dtype=float), np.arange(vmin, vmax + 1, dtype=float))
    u, v = uu.ravel(), vv.ravel()
    p0 = np.stack([(u / 32.0 + v / 16.0) * 0.5, (v / 16.0 - u / 32.0) * 0.5, np.zeros_like(u)], 1)
    p0d = p0 @ VIEW
    cd = C @ VIEW
    b = p0d[:, None] - cd[None, :]
    disc = b * b - ((p0 ** 2).sum(1)[:, None] - 2.0 * (p0 @ C.T) + (C ** 2).sum(1)[None, :]) + (RAD ** 2)[None, :]
    hit = disc >= 0.0
    sq = np.sqrt(np.where(hit, disc, 0.0))
    depth = np.where(hit, cd[None, :] + sq, -np.inf)

    hc = pup.hc
    for j in np.nonzero(CLIP)[0]:
        idx = np.nonzero(hit[:, j])[0]
        if len(idx) == 0:
            continue
        pred = CLIPS[int(CLIP[j])]
        res = np.full(len(idx), -np.inf)
        for sign in (-1.0, 1.0):          # back hit first, front hit overrides
            dd = cd[j] + sign * sq[idx, j]
            hp = p0[idx] + (dd - p0d[idx])[:, None] * VIEW
            loc = (hp - hc.o) @ hc.A
            ok = pred(loc[:, 0], loc[:, 1], loc[:, 2])
            res = np.where(ok, dd, res)
        depth[idx, j] = res

    nb = len(pup.bones)
    bo = np.array([bn.o for bn in pup.bones])
    ba = np.array([bn.A for bn in pup.bones])
    layers = {}
    for L in range(len(OVERLAYS) + 1):
        cols = np.nonzero(LAYER == L)[0]
        dl = depth[:, cols]
        a = np.argmax(dl, axis=1)
        best = dl[np.arange(len(a)), a]
        win = cols[a]
        valid = np.isfinite(best)
        hp = p0 + (np.where(valid, best, 0.0) - p0d)[:, None] * VIEW
        nrmv = (hp - C[win]) / RAD[win][:, None]
        flip = (nrmv @ VIEW) < 0.0
        nrmv[flip] *= -1.0
        layers[L] = dict(depth=np.where(valid, best, -np.inf), win=win, valid=valid, hp=hp, n=nrmv)
    assert nb == 16

    body = layers[0]
    # soft-union normals: blend normals of all same-group body spheres near the
    # front surface so capsule junctions do not quantise into dark creases
    gid = np.array(BONE_GROUP)[BONE]
    bcols = np.nonzero(LAYER == 0)[0]
    bv = body["valid"]
    dsub = depth[:, bcols]
    same = gid[bcols][None, :] == gid[body["win"]][:, None]
    wgt = np.where(np.isfinite(dsub) & same & bv[:, None],
                   np.exp(np.clip((dsub - np.where(bv, body["depth"], 0.0)[:, None]) / 0.018, -30.0, 0.0)), 0.0)
    wgt = wgt / RAD[bcols][None, :]
    tsub = np.where(np.isfinite(dsub), dsub, 0.0) - p0d[:, None]
    s0 = wgt.sum(1)
    s1 = (wgt * tsub).sum(1)
    nsm = p0 * s0[:, None] + VIEW[None, :] * s1[:, None] - wgt @ C[bcols]
    nl = np.linalg.norm(nsm, axis=1)
    ok = bv & (nl > 1e-9)
    body["n"] = np.where(ok[:, None], nsm / np.where(ok, nl, 1.0)[:, None], body["n"])
    valid = body["valid"].reshape(ny, nx)
    win = body["win"]
    part = np.where(body["valid"], PART[win], 0).reshape(ny, nx)
    bone = BONE[win]
    hp = body["hp"]
    n = body["n"]
    dep = body["depth"].reshape(ny, nx)

    # ---- lighting
    lam = np.clip(n @ LIGHT, 0.0, None)
    inten = 0.30 + 0.62 * lam + 0.08 * np.clip(n[:, 2], 0.0, None)
    inten *= 0.86 + 0.14 * np.clip(hp[:, 2] / 0.5, 0.0, 1.0)          # ground occlusion
    band = np.clip(np.floor((inten - 0.2) / 0.155), 0, 4).astype(np.int32)

    # ---- bone-local coordinates (for details and dirt noise)
    loc = np.einsum("pi,pij->pj", hp - bo[bone], ba[bone])
    partf = part.ravel()
    # dirt / gore noise (B)
    noise = 0.65 * vnoise3(loc * 9.0 + partf[:, None] * 7.31, 11) + 0.35 * vnoise3(loc * 21.0 + partf[:, None] * 3.17, 23)
    bval = np.clip((noise - 0.5) * 2.6 * 127.0 + 128.0, 0, 255).astype(np.int32)

    # ---- details in R
    sole = (partf == P_FOOT) & (hp[:, 2] < 0.022)
    band[sole] = np.maximum(band[sole] - 2, 0)
    belt = (partf == P_HIPS) & (loc[:, 2] > 0.075)
    band[belt] = np.minimum(band[belt], 1)
    buckle = belt & (np.abs(loc[:, 1]) < 0.024) & (loc[:, 0] > 0.05)
    band[buckle] = 4
    tl = loc
    crease = (partf == P_TORSO) & (bone == B_TORSO) & (tl[:, 2] < 0.13) & (tl[:, 2] > 0.0) & \
        (np.sin(tl[:, 2] * 95.0 + tl[:, 1] * 40.0 + noise * 5.0) > 0.95)
    band[crease] = np.maximum(band[crease] - 1, 0)
    hem = (partf == P_SHIN) & (loc[:, 2] > 0.385)
    band[hem] = np.maximum(band[hem] - 1, 0)
    knuck = (partf == P_HAND) & (loc[:, 2] > 0.045)
    band[knuck] = np.maximum(band[knuck] - 1, 0)
    band = band.reshape(ny, nx)

    # collar: torso pixels touching neck/head pixels
    nbp = neighbours4(part, 0)
    collar = (part == P_TORSO) & np.any([q == P_HEAD for q in nbp], axis=0)
    band[collar] = np.maximum(band[collar] - 1, 0)

    # occlusion edges: darken pixels whose neighbour is a closer, different limb group
    grp = np.where(valid, np.array(BONE_GROUP)[bone].reshape(ny, nx), -1)
    nbd = neighbours4(dep, -np.inf)
    nbg = neighbours4(grp, -1)
    occ = np.zeros_like(valid)
    for qd, qg in zip(nbd, nbg):
        occ |= valid & (qg >= 0) & (qg != grp) & (qd > dep + 0.045)
    band[occ] = np.maximum(band[occ] - 1, 0)

    rval = R_LEVELS[band]
    # nose shadow: skin pixel left of nose handled by lighting; face decals:
    for pos, pid, rv in pup.face_decals():
        nrm_out = nrm(pos - pup.hc.o)
        if np.dot(nrm_out, VIEW) < 0.18:
            continue
        s = project(pos)
        ix, iy = int(round(s[0])) - umin, int(round(s[1])) - vmin
        if 0 <= ix < nx and 0 <= iy < ny and part[iy, ix] == P_HEAD and \
                abs(dep[iy, ix] - float(pos @ VIEW)) < 0.04 and bone.reshape(ny, nx)[iy, ix] == B_HEAD:
            part[iy, ix] = pid
            rval[iy, ix] = rv

    # outline
    outline = dilate4(valid) & ~valid
    part = np.where(outline, P_OUTLINE, part)
    rval = np.where(outline, R_OUTLINE, rval)
    bimg = np.where(outline, 128, bval.reshape(ny, nx))

    # ---- overlays
    ov = {}
    body_mask = valid
    for li, name in enumerate(OVERLAYS, start=1):
        lay = layers[li]
        od = lay["depth"].reshape(ny, nx)
        m = lay["valid"].reshape(ny, nx) & (od > dep + 0.004)
        on = lay["n"]
        lam = np.clip(on @ LIGHT, 0.0, None)
        it = 0.30 + 0.62 * lam + 0.08 * np.clip(on[:, 2], 0.0, None)
        ob = np.clip(np.floor((it - 0.2) / 0.155), 0, 4).astype(np.int32).reshape(ny, nx)
        oloc = ((lay["hp"] - hc.o) @ hc.A)
        if name.startswith("hair") or name == "beard":
            strand = hash01(np.floor(oloc[:, 0] * 90).astype(np.int64), np.floor(oloc[:, 1] * 60).astype(np.int64),
                            np.floor(oloc[:, 2] * 40).astype(np.int64), np.full(len(oloc), li)).reshape(ny, nx)
            thr = 0.55 if name == "hair_buzz" else 0.72
            ob = np.where(strand > thr, np.maximum(ob - 1, 0), ob)
        if name == "backpack":
            tloc = (lay["hp"] - pup.torso.o) @ pup.torso.A
            seam = (np.abs(tloc[:, 2] - 0.22) < 0.014).reshape(ny, nx)
            ob = np.where(seam, np.maximum(ob - 1, 0), ob)
        # inner contour where the overlay borders visible body
        nbm = neighbours4(m, False)
        border = m & np.any([~q for q in nbm], axis=0)
        ob = np.where(border, np.maximum(ob - 1, 0), ob)
        grey = OV_LEVELS[ob]
        out = dilate4(m) & ~m & ~body_mask
        grey = np.where(out, OV_OUTLINE, grey)
        alpha = m | out
        ov[name] = (np.where(alpha, grey, 0), alpha)

    # ---- crop into frame
    fw, fh = frame_size
    ax, ay = anchor
    opaque = (part > 0)
    for name in OVERLAYS:
        opaque = opaque | ov[name][1]
    ys, xs = np.nonzero(opaque)
    fx = xs + umin + ax
    fy = ys + vmin + ay
    sides = (int(max(0, -fx.min())), int(max(0, fx.max() - (fw - 1))), int(max(0, -fy.min())),
             int(max(0, fy.max() - (fh - 1)))) if len(xs) else (0, 0, 0, 0)
    overflow = max(sides)

    def crop(a, fill=0):
        outa = np.full((fh, fw), fill, dtype=a.dtype)
        x0, y0 = umin + ax, vmin + ay
        sx0, sy0 = max(0, -x0), max(0, -y0)
        dx0, dy0 = max(0, x0), max(0, y0)
        w = min(nx - sx0, fw - dx0)
        h = min(ny - sy0, fh - dy0)
        if w > 0 and h > 0:
            outa[dy0:dy0 + h, dx0:dx0 + w] = a[sy0:sy0 + h, sx0:sx0 + w]
        return outa

    res = {"part": crop(part), "r": crop(rval), "b": crop(bimg), "overflow": overflow, "sides": sides,
           "ov": {k2: (crop(g), crop(a, False)) for k2, (g, a) in ov.items()}}

    # ---- hand info
    g = pup.grip
    s0 = project(g)
    s1 = project(g + 0.4 * pup.wdir)
    ang = math.degrees(math.atan2(s1[1] - s0[1], s1[0] - s0[0])) % 360.0
    hview = np.array([1.0, 1.0, 0.0]) / math.sqrt(2.0)       # horizontal "towards camera"
    torso_d = float(pup.torso.pt((0.0, 0.0, 0.22)) @ hview)
    behind = float(g @ hview) < torso_d - 0.03
    h0, h1 = pup.hand_r_prims
    hand_hit = np.any(hit[:, h0:h1], axis=1)
    if hand_hit.any():
        vis = body["valid"] & (win >= h0) & (win < h1)
        occluders = hand_hit & ~vis & body["valid"]
        occ_other = occluders & (np.array(BONE_GROUP)[bone] != G_ARM_R)
        if occ_other.sum() > 0.6 * hand_hit.sum():
            behind = True
    res["hand"] = [int(round(s0[0])), int(round(s0[1])), int(round(ang)) % 360, int(behind)]
    return res


# --------------------------------------------------------------------------
# Animations (poses are authored in body-local metres/degrees)
# --------------------------------------------------------------------------
def walk_foot(psi, s, lift, toe_up=30.0, heel_up=34.0):
    stance = math.sin(psi) > 1e-6
    lf = 0.0 if stance else lift * max(0.0, -math.sin(psi))
    c = math.cos(psi)
    pitch = toe_up * max(0.0, c) ** 3 - heel_up * max(0.0, -c) ** 1.4
    return {"p": (s * c, 0.105), "lift": lf, "pitch": pitch}


def anim_idle():
    return [make_pose(pelvis=(0.0, 0.006, 0.912), prot=(0.0, 0.0, 2.0), spine=(0.0, 3.0, -2.0))]


def anim_walk(n=6):
    out = []
    for i in range(n):
        ph = 2.0 * math.pi * i / n
        swing = 30.0 * math.cos(ph)
        hands = {}
        for side, a in (("R", swing), ("L", -swing)):
            ar = math.radians(a)
            reach = 0.55 - 0.07 * max(0.0, math.sin(ar)) * 2.0
            hands[side] = {"p": (reach * math.sin(ar) + 0.03, 0.05, -reach * math.cos(ar)),
                           "pole": (-0.8, 0.3, -0.2)}
        out.append(make_pose(
            pelvis=(0.0, 0.0, 0.915 - 0.03 * (0.5 + 0.5 * math.cos(2 * ph))),
            prot=(6.0 * math.cos(ph), 0.0, 2.5 * math.sin(ph)),
            spine=(-10.0 * math.cos(ph), 5.0, -2.0 * math.sin(ph)),
            neck=(4.0 * math.cos(ph), -4.0, 0.0),
            feet={"L": walk_foot(ph, 0.26, 0.1), "R": walk_foot(ph + math.pi, 0.26, 0.1)},
            hands=hands))
    return out


def anim_sneak(n=4):
    out = []
    for i in range(n):
        ph = 2.0 * math.pi * i / n + math.pi / 4
        hands = {}
        for side, sg in (("R", 1.0), ("L", -1.0)):
            hands[side] = {"p": (0.24 + 0.06 * sg * math.cos(ph), 0.1, -0.36), "pole": (-0.3, 0.9, -0.3)}
        out.append(make_pose(
            pelvis=(-0.05, 0.0, 0.72 - 0.015 * abs(math.sin(ph))),
            prot=(5.0 * math.cos(ph), 14.0, 0.0), spine=(-6.0 * math.cos(ph), 20.0, 0.0),
            neck=(0.0, -26.0, 0.0),
            feet={"L": dict(walk_foot(ph, 0.18, 0.07, 10.0, 18.0), p=(0.18 * math.cos(ph) - 0.02, 0.13)),
                  "R": dict(walk_foot(ph + math.pi, 0.18, 0.07, 10.0, 18.0),
                            p=(0.18 * math.cos(ph + math.pi) - 0.02, 0.13))},
            hands=hands))
    return out


def anim_attack():
    feet0 = {"L": {"p": (0.05, 0.11)}, "R": {"p": (-0.17, 0.12), "pitch": -12.0}}
    feet1 = {"L": {"p": (0.07, 0.11)}, "R": {"p": (-0.2, 0.12), "pitch": -20.0}}
    return [
        make_pose(prot=(-14.0, 0.0, 0.0), spine=(-24.0, -4.0, -3.0), neck=(26.0, 0.0, 0.0), feet=feet0,
                  hands={"R": {"p": (-0.06, 0.12, 0.2), "pole": (-0.1, 1.0, 0.4)},
                         "L": {"p": (0.24, -0.04, -0.32), "pole": (-0.4, 0.8, -0.4)}},
                  wdir=(-0.55, 0.2, 0.8)),
        make_pose(pelvis=(0.0, 0.0, 0.89), prot=(10.0, 0.0, 0.0), spine=(16.0, 10.0, 0.0), neck=(-18.0, -6.0, 0.0),
                  feet=feet1,
                  hands={"R": {"p": (0.42, -0.06, -0.1), "pole": (-0.3, 0.8, -0.6)},
                         "L": {"p": (0.1, 0.06, -0.44)}},
                  wdir=(1.0, -0.2, -0.08)),
        make_pose(pelvis=(0.0, 0.0, 0.88), prot=(16.0, 0.0, 0.0), spine=(26.0, 16.0, 0.0), neck=(-30.0, -8.0, 0.0),
                  feet=feet1,
                  hands={"R": {"p": (0.27, -0.3, -0.36), "pole": (-0.4, 1.0, -0.2)},
                         "L": {"p": (-0.06, 0.1, -0.47)}},
                  wdir=(0.3, -1.0, -0.55), wmode="b"),
        make_pose(pelvis=(-0.01, 0.0, 0.905), prot=(6.0, 0.0, 0.0), spine=(8.0, 6.0, 0.0), neck=(-10.0, -3.0, 0.0),
                  feet={"L": {"p": (0.04, 0.11)}, "R": {"p": (-0.1, 0.11)}},
                  hands={"R": {"p": (0.2, 0.03, -0.34), "pole": (-0.6, 0.6, -0.4)},
                         "L": {"p": (0.1, 0.05, -0.46)}},
                  wdir=(0.45, 0.3, 0.85)),
    ]


def anim_aim():
    feet = {"L": {"p": (0.04, 0.12)}, "R": {"p": (-0.14, 0.12)}}
    return [
        make_pose(spine=(6.0, 2.0, 0.0), neck=(-6.0, 3.0, 0.0), feet=feet,
                  hands={"R": {"p": (0.4, -0.12, -0.04), "pole": (-0.1, 0.8, -1.0)},
                         "L": {"p": (0.37, -0.12, -0.08), "pole": (-0.1, 0.8, -1.0)}},
                  wdir=(1.0, 0.0, 0.0), wmode="b"),
        make_pose(pelvis=(-0.01, 0.0, 0.915), spine=(6.0, -3.0, 0.0), neck=(-6.0, -3.0, 0.0), feet=feet,
                  hands={"R": {"p": (0.33, -0.12, 0.01), "pole": (-0.1, 0.8, -1.0)},
                         "L": {"p": (0.31, -0.12, -0.04), "pole": (-0.1, 0.8, -1.0)}},
                  wdir=(1.0, 0.0, 0.32), wmode="b"),
    ]


def anim_reload():
    return [
        make_pose(spine=(4.0, 6.0, 0.0), neck=(-4.0, 18.0, 0.0),
                  hands={"R": {"p": (0.26, -0.1, -0.25), "pole": (-0.5, 0.8, -0.4)},
                         "L": {"p": (0.27, -0.13, -0.3), "pole": (-0.5, 0.8, -0.4)}},
                  wdir=(0.9, -0.25, 0.45)),
        make_pose(spine=(6.0, 8.0, 0.0), neck=(-4.0, 22.0, 0.0),
                  hands={"R": {"p": (0.24, -0.09, -0.21), "pole": (-0.5, 0.8, -0.4)},
                         "L": {"p": (0.16, -0.04, -0.44), "pole": (-0.6, 0.6, -0.3)}},
                  wdir=(0.85, -0.3, 0.55)),
    ]


def anim_push():
    return [
        make_pose(spine=(0.0, -2.0, 0.0), feet={"L": {"p": (0.03, 0.11)}, "R": {"p": (-0.12, 0.11)}},
                  hands={"R": {"p": (0.13, -0.03, -0.17), "pole": (-0.6, 1.0, -0.2)},
                         "L": {"p": (0.13, -0.03, -0.17), "pole": (-0.6, 1.0, -0.2)}},
                  wdir=(0.7, 0.0, 0.7)),
        make_pose(pelvis=(0.02, 0.0, 0.89), spine=(0.0, 11.0, 0.0), neck=(0.0, -9.0, 0.0),
                  feet={"L": {"p": (0.07, 0.12)}, "R": {"p": (-0.2, 0.12), "pitch": -18.0}},
                  hands={"R": {"p": (0.35, -0.09, -0.1), "pole": (-0.3, 0.8, -0.8)},
                         "L": {"p": (0.35, -0.09, -0.1), "pole": (-0.3, 0.8, -0.8)}},
                  wdir=(0.7, 0.0, 0.7)),
        make_pose(pelvis=(0.01, 0.0, 0.9), spine=(0.0, 6.0, 0.0), neck=(0.0, -5.0, 0.0),
                  feet={"L": {"p": (0.05, 0.12)}, "R": {"p": (-0.16, 0.12), "pitch": -8.0}},
                  hands={"R": {"p": (0.27, -0.07, -0.18), "pole": (-0.4, 0.8, -0.6)},
                         "L": {"p": (0.27, -0.07, -0.18), "pole": (-0.4, 0.8, -0.6)}},
                  wdir=(0.7, 0.0, 0.7)),
    ]


def anim_hit():
    return [
        make_pose(pelvis=(-0.05, 0.0, 0.895), prot=(0.0, -5.0, 0.0), spine=(-8.0, -14.0, 5.0),
                  neck=(10.0, -20.0, -8.0),
                  feet={"L": {"p": (0.03, 0.11)}, "R": {"p": (-0.07, 0.12)}},
                  hands={"R": {"p": (0.14, 0.16, -0.33), "pole": (-0.5, 0.6, -0.3)},
                         "L": {"p": (0.16, 0.14, -0.3), "pole": (-0.5, 0.6, -0.3)}},
                  wdir=(0.6, 0.3, 0.7)),
        make_pose(pelvis=(-0.03, 0.0, 0.905), prot=(0.0, -2.0, 0.0), spine=(-4.0, -6.0, 2.0),
                  neck=(4.0, -9.0, -3.0),
                  feet={"L": {"p": (0.02, 0.11)}, "R": {"p": (-0.05, 0.11)}},
                  hands={"R": {"p": (0.07, 0.09, -0.45)}, "L": {"p": (0.08, 0.08, -0.44)}}),
    ]


def anim_dodge():
    return [
        make_pose(pelvis=(0.0, -0.12, 0.86), prot=(0.0, 0.0, -9.0), spine=(0.0, 6.0, -13.0), neck=(0.0, 0.0, 10.0),
                  feet={"L": {"p": (-0.02, 0.27)}, "R": {"p": (-0.05, -0.03), "pitch": -10.0}},
                  hands={"R": {"p": (0.05, 0.22, -0.42), "pole": (-0.5, 0.6, -0.2)},
                         "L": {"p": (0.08, 0.14, -0.46)}}),
        make_pose(pelvis=(0.0, -0.06, 0.89), prot=(0.0, 0.0, -4.0), spine=(0.0, 4.0, -6.0), neck=(0.0, 0.0, 4.0),
                  feet={"L": {"p": (-0.02, 0.21)}, "R": {"p": (-0.04, 0.06)}},
                  hands={"R": {"p": (0.04, 0.12, -0.5)}, "L": {"p": (0.05, 0.1, -0.5)}}),
    ]


def anim_zwalk(n=6):
    out = []
    for i in range(n):
        ph = 2.0 * math.pi * i / n
        lf = walk_foot(ph, 0.22, 0.09)
        rf = walk_foot(ph + math.pi, 0.11, 0.02, 4.0, 10.0)
        rf["pitch"] = rf["pitch"] - 22.0        # dragging foot: toes scrape
        rf["p"] = (0.11 * math.cos(ph + math.pi) - 0.04, 0.12)
        limp = 0.04 * max(0.0, math.sin(ph))      # sink when weight is on the bad leg
        out.append(make_pose(
            pelvis=(0.0, 0.0, 0.895 - limp - 0.015 * math.cos(2 * ph)),
            prot=(7.0 * math.cos(ph), 0.0, 6.0 + 4.0 * math.sin(ph)),
            spine=(-5.0 * math.cos(ph), 16.0 + 3.0 * math.sin(2 * ph), -7.0 + 3.0 * math.sin(ph + 0.6)),
            neck=(9.0 * math.sin(ph), 14.0 + 6.0 * math.cos(ph), -20.0 + 10.0 * math.sin(ph + 1.1)),
            feet={"L": lf, "R": rf},
            hands={"R": {"p": (0.34 + 0.03 * math.sin(ph), 0.02, -0.04 + 0.04 * math.sin(ph + 1.0)),
                         "pole": (-0.3, 0.6, -1.0)},
                   "L": {"p": (0.3 + 0.03 * math.cos(ph), 0.05, -0.16 + 0.04 * math.cos(ph)),
                         "pole": (-0.3, 0.6, -1.0)}},
            droop=1.1))
    return out


def anim_zattack():
    lunge_feet = {"L": {"p": (0.08, 0.12)}, "R": {"p": (-0.2, 0.12), "pitch": -22.0}}
    return [
        make_pose(pelvis=(-0.02, 0.0, 0.905), spine=(0.0, -7.0, 0.0), neck=(0.0, -16.0, 6.0),
                  feet={"L": {"p": (0.03, 0.12)}, "R": {"p": (-0.07, 0.12)}},
                  hands={"R": {"p": (0.14, 0.16, 0.1), "pole": (-0.3, 0.8, -0.6)},
                         "L": {"p": (0.14, 0.16, 0.08), "pole": (-0.3, 0.8, -0.6)}},
                  droop=0.8, mouth=1),
        make_pose(pelvis=(0.02, 0.0, 0.87), spine=(0.0, 14.0, 0.0), neck=(0.0, -4.0, 0.0), feet=lunge_feet,
                  hands={"R": {"p": (0.33, 0.08, -0.04), "pole": (-0.3, 0.8, -0.8)},
                         "L": {"p": (0.33, 0.08, -0.04), "pole": (-0.3, 0.8, -0.8)}},
                  droop=0.6, mouth=1),
        make_pose(pelvis=(0.02, 0.0, 0.86), spine=(0.0, 22.0, 0.0), neck=(0.0, 26.0, 0.0), neck_fwd=0.035,
                  feet=lunge_feet,
                  hands={"R": {"p": (0.27, -0.1, -0.16), "pole": (-0.3, 1.0, -0.5)},
                         "L": {"p": (0.27, -0.1, -0.16), "pole": (-0.3, 1.0, -0.5)}},
                  droop=0.3, mouth=1),
        make_pose(pelvis=(0.01, 0.0, 0.89), spine=(0.0, 12.0, 0.0), neck=(0.0, 8.0, -8.0),
                  feet={"L": {"p": (0.05, 0.12)}, "R": {"p": (-0.1, 0.12)}},
                  hands={"R": {"p": (0.3, 0.04, -0.18), "pole": (-0.3, 0.6, -1.0)},
                         "L": {"p": (0.28, 0.05, -0.22), "pole": (-0.3, 0.6, -1.0)}},
                  droop=1.0),
    ]


def anim_fall():
    return [
        make_pose(pelvis=(-0.02, 0.0, 0.74), prot=(0.0, -4.0, 4.0), spine=(0.0, -6.0, 5.0), neck=(0.0, -10.0, 10.0),
                  feet={"L": {"p": (0.07, 0.12)}, "R": {"p": (-0.03, 0.13)}},
                  hands={"R": {"p": (0.1, 0.26, -0.2), "pole": (-0.5, 0.6, -0.3)},
                         "L": {"p": (0.06, 0.22, -0.16), "pole": (-0.5, 0.6, -0.3)}}),
        make_pose(pelvis=(-0.04, 0.0, 0.4), prot=(0.0, -42.0, 6.0), spine=(0.0, -14.0, 4.0), neck=(0.0, 16.0, 8.0),
                  feet={"L": {"p": (0.42, 0.13)}, "R": {"p": (0.34, 0.15), "pitch": 20.0}},
                  hands={"R": {"p": (-0.05, 0.3, -0.24), "pole": (-0.4, 0.6, 0.2)},
                         "L": {"p": (-0.08, 0.28, -0.2), "pole": (-0.4, 0.6, 0.2)}}),
        make_pose(pelvis=(0.0, 0.0, 0.13), prot=(0.0, -80.0, 4.0), spine=(0.0, -8.0, 0.0), neck=(0.0, 14.0, 6.0),
                  feet={"L": {"p": (0.64, 0.14, 0.14), "pitch": 50.0}, "R": {"p": (0.56, 0.2, 0.07), "pitch": 70.0}},
                  hands={"R": {"p": (-0.2, 0.42, 0.06), "mode": "w", "pole": (0.0, 0.5, 1.0), "pole_mode": "w"},
                         "L": {"p": (-0.3, 0.36, 0.06), "mode": "w", "pole": (0.0, 0.5, 1.0), "pole_mode": "w"}},
                  lying=True),
        make_pose(pelvis=(0.0, 0.0, 0.11), prot=(0.0, -88.0, 6.0), spine=(0.0, -2.0, -5.0), neck=(40.0, 4.0, 0.0),
                  feet={"L": {"p": (0.46, 0.3, 0.05), "pitch": 60.0, "yaw": -40.0, "knee": (0.2, 1.0, 0.3)},
                        "R": {"p": (0.72, 0.2, 0.06), "pitch": 85.0, "yaw": 20.0}},
                  hands={"R": {"p": (-0.18, 0.56, 0.04), "mode": "w", "pole": (0.0, 0.3, 1.0), "pole_mode": "w"},
                         "L": {"p": (-0.46, 0.3, 0.04), "mode": "w", "pole": (0.0, 0.3, 1.0), "pole_mode": "w"}},
                  lying=True),
    ]


def anim_crawl():
    out = []
    reach = (0.9, 0.13, 0.2)
    plant = (0.84, 0.15, 0.03)
    pull = (0.3, 0.27, 0.03)
    back = (0.5, 0.28, 0.12)
    pole = {"pole": (-0.3, 1.0, 0.6), "pole_mode": "w", "mode": "w"}
    seq = [(reach, pull), (plant, back), (pull, reach), (back, plant)]
    legs = [((-0.6, 0.3, 0.14), (-0.86, 0.14, 0.05)), ((-0.72, 0.24, 0.08), (-0.8, 0.16, 0.06)),
            ((-0.86, 0.14, 0.05), (-0.6, 0.3, 0.14)), ((-0.8, 0.16, 0.06), (-0.72, 0.24, 0.08))]
    for i in range(4):
        hr, hl = seq[i]
        fr, fl = legs[i]
        sway = (-1.0, 0.0, 1.0, 0.0)[i]
        out.append(make_pose(
            pelvis=(0.0, 0.0, 0.12), prot=(4.0 * sway, 86.0, 5.0 * sway), spine=(-4.0 * sway, -20.0, -3.0 * sway),
            neck=(0.0, -52.0, 0.0),
            feet={"R": {"p": fr, "pitch": -80.0, "knee": (1.0, 0.4, 0.0)},
                  "L": {"p": fl, "pitch": -80.0, "knee": (1.0, 0.4, 0.0)}},
            hands={"R": dict(pole, p=hr), "L": dict(pole, p=hl)},
            droop=0.4, lying=True, mouth=1))
    return out


ANIMS = {"idle": anim_idle, "walk": anim_walk, "sneak": anim_sneak, "attack": anim_attack, "aim": anim_aim,
         "reload": anim_reload, "push": anim_push, "hit": anim_hit, "dodge": anim_dodge, "zwalk": anim_zwalk,
         "zattack": anim_zattack, "fall": anim_fall, "crawl": anim_crawl}


# --------------------------------------------------------------------------
# Sheet generation with contract fit
# --------------------------------------------------------------------------
def render_anim(name, d, frame, anchor, verbose):
    poses = ANIMS[name]()

    def attempt(tw, k):
        frames, worst = [], 0
        for i, pose in enumerate(poses):
            twist = tw * (0.0, 0.35, 0.75, 1.0)[i] if name == "fall" else 0.0
            res = raster(Puppet(pose, d, k=float(k), twist=twist), frame, anchor)
            worst = max(worst, res["overflow"])
            frames.append(res)
        return worst, frames

    if name == "fall":
        cands = []
        for tw in (0.0, 25.0, -25.0, 45.0, -45.0, 65.0, -65.0, 90.0, -90.0):
            for k in (1.0, 0.85, 0.7, 0.55):
                cands.append((abs(tw) / 45.0 + (1.0 - k) * 3.0, tw, k))
        cands.sort()
        best = None
        for _, tw, k in cands:
            worst, frames = attempt(tw, k)
            if best is None or worst < best[0]:
                best = (worst, tw, k, frames)
            if worst == 0:
                break
    else:
        worst, frames = attempt(0.0, 1.0)
        best = (worst, 0.0, 1.0, frames)
        if worst:
            lo, hi = 0.12, 1.0                    # binary search the largest fitting spread
            wlo, flo = attempt(0.0, lo)
            best = (wlo, 0.0, lo, flo)
            if wlo == 0:
                for _ in range(6):
                    mid = 0.5 * (lo + hi)
                    wm, fm = attempt(0.0, mid)
                    if wm == 0:
                        lo, best = mid, (0, 0.0, mid, fm)
                    else:
                        hi = mid
    worst, tw, k, frames = best
    if verbose and (k < 0.999 or tw != 0.0 or worst):
        print(f"  fit {name:8s} d{d}: k={k:.2f} twist={tw:+.0f} overflow={worst}px")
    return frames


def build_sheets(verbose):
    sheets = {}
    hand = {}
    for kind, anims, frame, anchor, ovnames in (
            ("stand", STAND_ANIMS, STAND_FRAME, STAND_ANCHOR, OVERLAYS),
            ("ground", GROUND_ANIMS, GROUND_FRAME, GROUND_ANCHOR, GROUND_OVERLAYS)):
        fw, fh = frame
        cols = sum(c for _, c, _ in anims)
        W, H = cols * fw, N_DIRS * fh
        body = np.zeros((H, W, 4), dtype=np.uint8)
        ovs = {o: np.zeros((H, W, 4), dtype=np.uint8) for o in ovnames}
        col = 0
        for name, count, _fps in anims:
            if kind == "stand":
                hand[name] = []
            for d in range(N_DIRS):
                frames = render_anim(name, d, frame, anchor, verbose)
                assert len(frames) == count, (name, len(frames))
                if kind == "stand":
                    hand[name].append([f["hand"] for f in frames])
                for i, f in enumerate(frames):
                    x0, y0 = (col + i) * fw, d * fh
                    part = f["part"]
                    m = part > 0
                    tile = np.zeros((fh, fw, 4), dtype=np.uint8)
                    tile[..., 0] = np.where(m, f["r"], 0)
                    tile[..., 1] = np.where(m, part * 16 + 8, 0)
                    tile[..., 2] = np.where(m, f["b"], 0)
                    tile[..., 3] = np.where(m, 255, 0)
                    body[y0:y0 + fh, x0:x0 + fw] = tile
                    for o in ovnames:
                        g, a = f["ov"][o]
                        t2 = np.zeros((fh, fw, 4), dtype=np.uint8)
                        for c in range(3):
                            t2[..., c] = np.where(a, g, 0)
                        t2[..., 3] = np.where(a, 255, 0)
                        ovs[o][y0:y0 + fh, x0:x0 + fw] = t2
            col += count
        sheets[kind] = (body, ovs)
    return sheets, hand


def anim_table(anims):
    out, col = {}, 0
    for name, count, fps in anims:
        out[name] = {"start": col, "count": count, "fps": fps}
        col += count
    return out


# --------------------------------------------------------------------------
# Weapons (side view, pointing right, ~45 px per metre)
# --------------------------------------------------------------------------
OUTLINE_RGB = (22, 19, 17)
WOOD = [(64, 46, 32), (98, 72, 48), (130, 98, 66), (154, 122, 86)]
WOOD_DARK = [(52, 38, 28), (78, 58, 40), (104, 78, 54), (124, 96, 68)]
STEEL = [(58, 60, 62), (96, 100, 100), (136, 138, 134), (176, 176, 168)]
IRON = [(40, 40, 42), (62, 62, 64), (88, 88, 88), (114, 112, 108)]
GUN = [(28, 30, 32), (44, 46, 48), (64, 66, 68), (88, 90, 90)]
OLIVE = [(40, 44, 34), (56, 62, 46), (76, 82, 60), (96, 100, 76)]
TAPE = [(30, 30, 30), (42, 41, 40), (56, 54, 52), (68, 66, 62)]
RUBBER = [(26, 26, 26), (36, 36, 36), (48, 48, 48), (60, 60, 58)]
REDPAINT = [(70, 30, 26), (100, 42, 34), (124, 56, 44), (140, 72, 58)]
RUST = (108, 60, 36)
BLOOD = (84, 22, 20)


class Spr:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.a = np.zeros((h, w, 4), dtype=np.uint8)

    def px(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.a[y, x, :3] = c[:3]
            self.a[y, x, 3] = 255

    def bar(self, x0, x1, yc, half, pal, half1=None):
        """Horizontal shaded bar from x0..x1 inclusive, centre yc (float),
        half thickness tapering from half to half1."""
        half1 = half if half1 is None else half1
        for x in range(x0, x1 + 1):
            t = 0.0 if x1 == x0 else (x - x0) / (x1 - x0)
            hh = half + (half1 - half) * t
            for y in range(self.h):
                dy = y + 0.5 - yc
                if abs(dy) <= hh + 1e-6:
                    rel = (dy + hh) / (2 * hh + 1e-6)
                    idx = 3 if rel < 0.25 else 2 if rel < 0.55 else 1 if rel < 0.8 else 0
                    self.px(x, y, pal[idx])

    def rect(self, x0, y0, x1, y1, pal, shade=True):
        for y in range(y0, y1 + 1):
            rel = (y - y0) / max(1, (y1 - y0))
            idx = 3 if rel < 0.2 else 2 if rel < 0.55 else 1 if rel < 0.85 else 0
            for x in range(x0, x1 + 1):
                self.px(x, y, pal[idx] if shade else pal[2])

    def grime(self, seed, amount=0.18, stains=()):
        h, w = self.h, self.w
        ys, xs = np.mgrid[0:h, 0:w]
        n = hash01(xs, ys, np.full_like(xs, seed))
        m = self.a[..., 3] > 0
        dark = m & (n < amount)
        self.a[..., :3][dark] = (self.a[..., :3][dark] * 0.78).astype(np.uint8)
        for (cx, cy, r, col) in stains:
            sel = m & ((xs - cx) ** 2 + ((ys - cy) * 1.6) ** 2 <= r * r) & (n < 0.75)
            self.a[..., :3][sel] = col

    def finish(self):
        m = self.a[..., 3] > 0
        out = dilate4(m) & ~m
        self.a[out] = (*OUTLINE_RGB, 255)
        return self.a


def wpn_bat():
    s = Spr(41, 8)
    s.bar(1, 2, 4.0, 1.5, WOOD_DARK)
    s.bar(3, 14, 4.0, 1.0, TAPE)
    s.bar(15, 27, 4.0, 1.0, WOOD, 2.0)
    s.bar(28, 38, 4.0, 2.0, WOOD)
    s.bar(39, 39, 4.0, 1.5, WOOD)
    s.grime(1, 0.2, [(35, 4, 2.2, BLOOD), (31, 5, 1.3, (70, 20, 18))])
    return s.finish(), (6, 4)


def wpn_axe():
    s = Spr(36, 14)
    s.bar(1, 30, 7.0, 1.0, WOOD)
    s.bar(1, 8, 7.0, 1.0, WOOD_DARK)
    s.rect(28, 4, 31, 9, IRON)
    for y in range(3, 13):
        x_end = 33 if 4 <= y <= 11 else 32
        for x in range(32, x_end + 1):
            s.px(x, y, STEEL[2] if y < 8 else STEEL[1])
    for y in range(2, 13):
        s.px(34, y, STEEL[3])
    s.rect(26, 5, 27, 8, IRON)
    s.grime(2, 0.2, [(33, 9, 1.6, BLOOD), (29, 5, 1.0, RUST)])
    return s.finish(), (4, 7)


def wpn_pickaxe():
    """Pickaxe held like the axe: haft along x, crescent head across its end (v0.4)."""
    s = Spr(36, 18)
    s.bar(1, 30, 9.0, 1.0, WOOD)
    s.bar(1, 8, 9.0, 1.0, WOOD_DARK)
    for y in range(18):
        d = (y + 0.5 - 9.0) / 8.0
        if abs(d) > 1.0:
            continue
        xc = 31.5 - 3.4 * d * d
        half = 1.7 * (1.0 - 0.6 * abs(d)) + 0.35
        for x in range(24, 36):
            if abs(x + 0.5 - xc) <= half:
                s.px(x, y, IRON[3] if y < 6 else IRON[2] if y < 12 else IRON[1])
    s.rect(29, 7, 33, 11, IRON)
    for (x, y) in ((28, 1), (28, 16), (29, 2), (29, 15)):
        s.px(x, y, STEEL[3])
    s.grime(11, 0.2, [(31, 13, 1.2, RUST)])
    return s.finish(), (4, 9)


def wpn_hammer():
    s = Spr(19, 10)
    s.bar(1, 14, 5.0, 1.0, WOOD)
    s.bar(1, 6, 5.0, 1.0, RUBBER)
    s.rect(13, 1, 16, 8, IRON)
    s.rect(15, 1, 17, 3, STEEL)
    s.grime(3, 0.15, [(15, 6, 1.0, RUST)])
    return s.finish(), (3, 5)


def wpn_crowbar():
    s = Spr(31, 10)
    s.bar(3, 25, 5.0, 1.0, REDPAINT)
    s.px(1, 3, IRON[2]); s.px(2, 3, IRON[2]); s.px(2, 4, IRON[1]); s.px(1, 2, IRON[2])
    s.bar(26, 27, 5.0, 1.0, IRON)
    for (x, y) in ((28, 5), (28, 6), (28, 7), (27, 8), (26, 8), (25, 8)):
        s.px(x, y, IRON[2])
    s.px(29, 6, IRON[1])
    s.grime(4, 0.25, [(12, 5, 1.6, RUST), (20, 4, 1.2, RUST)])
    return s.finish(), (7, 5)


def wpn_knife():
    s = Spr(14, 6)
    s.bar(1, 5, 3.0, 1.0, RUBBER)
    s.px(6, 2, IRON[2]); s.px(6, 3, IRON[1]); s.px(6, 1, IRON[2]); s.px(6, 4, IRON[1])
    s.bar(7, 11, 3.0, 1.0, STEEL, 0.6)
    s.px(12, 2, STEEL[3])
    s.grime(5, 0.1)
    return s.finish(), (3, 3)


def wpn_machete():
    s = Spr(30, 8)
    s.bar(1, 6, 4.0, 1.0, WOOD_DARK)
    s.px(3, 3, (150, 140, 120)); s.px(5, 4, (150, 140, 120))
    s.rect(7, 2, 7, 6, IRON)
    for x in range(8, 28):
        top = 2 if x < 24 else 2 + (x - 23) // 2
        bot = 5 if x < 26 else 4
        for y in range(top, bot + 1):
            s.px(x, y, STEEL[3] if y == top else STEEL[2] if y < 4 else STEEL[1])
    s.grime(6, 0.18, [(19, 4, 2.0, BLOOD), (12, 3, 1.0, RUST)])
    return s.finish(), (3, 4)


def wpn_shovel():
    s = Spr(49, 12)
    for (x, y) in ((1, 4), (1, 5), (1, 6), (1, 7), (2, 3), (2, 8), (3, 3), (3, 8), (4, 4), (4, 7)):
        s.px(x, y, WOOD_DARK[2])
    s.bar(5, 38, 6.0, 1.0, WOOD)
    s.rect(38, 5, 40, 7, IRON)
    for x in range(41, 48):
        half = 4.5 if x < 46 else 3.5 - (x - 46)
        for y in range(12):
            if abs(y + 0.5 - 6.0) <= half:
                s.px(x, y, IRON[3] if y < 4 else IRON[2] if y < 8 else IRON[1])
    s.grime(7, 0.25, [(44, 8, 2.0, (70, 56, 40)), (42, 4, 1.2, RUST)])
    return s.finish(), (3, 6)


def wpn_pipe():
    s = Spr(28, 8)
    s.bar(1, 22, 4.0, 1.5, IRON)
    s.rect(23, 1, 26, 6, IRON)
    for x in range(23, 27):
        s.px(x, 1, (120, 116, 108))
    s.grime(8, 0.28, [(8, 4, 1.8, RUST), (17, 3, 1.4, RUST), (24, 5, 1.2, BLOOD)])
    return s.finish(), (4, 4)


def wpn_spear():
    s = Spr(66, 8)
    s.bar(1, 50, 4.0, 1.0, WOOD)
    for x in (46, 47, 48, 49, 50):
        s.px(x, 3, TAPE[2]); s.px(x, 4, TAPE[1])
    s.bar(51, 63, 4.0, 1.5, STEEL, 0.4)
    s.grime(9, 0.18, [(58, 4, 1.6, BLOOD)])
    return s.finish(), (20, 4)


def wpn_plank_nails():
    s = Spr(42, 12)
    s.bar(1, 39, 6.0, 2.0, WOOD)
    s.bar(1, 8, 6.0, 2.0, TAPE)
    for x in (22, 27, 31, 35, 38):
        s.px(x, 3, STEEL[3]); s.px(x, 2, STEEL[2])
    for x in (24, 29, 33, 37):
        s.px(x, 8, STEEL[2]); s.px(x, 9, STEEL[1])
    s.grime(10, 0.22, [(33, 6, 2.4, BLOOD), (26, 5, 1.4, (70, 20, 18))])
    return s.finish(), (4, 6)


def wpn_frying_pan():
    s = Spr(25, 12)
    s.bar(1, 11, 6.0, 1.0, RUBBER)
    s.px(11, 6, IRON[2])
    for y in range(12):
        for x in range(12, 25):
            e = ((x + 0.5 - 18.0) / 6.2) ** 2 + ((y + 0.5 - 6.0) / 4.6) ** 2
            if e <= 1.0:
                s.px(x, y, IRON[1] if e > 0.55 else (32, 32, 34) if y > 4 else IRON[2])
    s.grime(11, 0.15, [(17, 7, 1.4, RUST)])
    return s.finish(), (3, 6)


def wpn_golf_club():
    s = Spr(48, 8)
    s.bar(1, 9, 3.0, 1.0, RUBBER)
    s.bar(10, 42, 3.0, 0.5, STEEL)
    s.rect(42, 3, 44, 5, IRON)
    s.px(45, 5, IRON[2]); s.px(45, 4, IRON[1])
    s.grime(12, 0.12, [(43, 4, 1.0, BLOOD)])
    return s.finish(), (4, 3)


def wpn_wrench():
    s = Spr(20, 10)
    for y in range(2, 8):
        for x in range(1, 5):
            if (x - 2.5) ** 2 + ((y + 0.5 - 5.0)) ** 2 <= 6.5 and not ((x - 2.5) ** 2 + (y + 0.5 - 5.0) ** 2 < 1.5):
                s.px(x, y, STEEL[2] if y < 5 else STEEL[1])
    s.bar(5, 14, 5.0, 1.0, STEEL)
    s.rect(15, 2, 17, 8, STEEL)
    for y in (4, 5, 6):
        s.a[y, 17] = 0
    s.px(18, 2, STEEL[1]); s.px(18, 8, STEEL[1])
    s.grime(13, 0.22, [(10, 5, 1.2, RUST)])
    return s.finish(), (7, 5)


def wpn_pistol():
    s = Spr(13, 9)
    s.rect(1, 1, 10, 3, GUN)
    s.px(10, 1, GUN[1])
    s.rect(2, 4, 4, 7, GUN)
    s.px(5, 4, GUN[2]); s.px(6, 4, GUN[1]); s.px(5, 5, GUN[0])
    s.px(4, 7, GUN[0])
    s.grime(14, 0.1)
    return s.finish(), (3, 5)


def wpn_revolver():
    s = Spr(15, 9)
    s.rect(6, 2, 13, 3, STEEL)
    s.rect(4, 1, 7, 4, IRON)
    s.px(1, 3, WOOD_DARK[2])
    s.rect(1, 4, 3, 7, WOOD_DARK)
    s.px(4, 5, IRON[1])
    s.grime(15, 0.12)
    return s.finish(), (2, 5)


def wpn_shotgun():
    s = Spr(48, 10)
    for x in range(1, 13):
        top = 3 if x > 4 else 2
        bot = 6 if x < 6 else 5
        for y in range(top, bot + 1):
            s.px(x, y, WOOD[3] if y == top else WOOD[2] if y < bot else WOOD[1])
    s.rect(13, 2, 20, 5, GUN)
    s.px(16, 6, GUN[1]); s.px(17, 6, GUN[0])
    s.bar(21, 45, 3.0, 1.0, GUN)
    s.bar(24, 33, 5.0, 1.0, WOOD)
    s.grime(16, 0.15, [(6, 4, 1.4, (70, 50, 36))])
    return s.finish(), (13, 5)


def wpn_rifle():
    s = Spr(48, 12)
    for x in range(1, 11):
        for y in range(3, 8 if x < 4 else 7):
            s.px(x, y, OLIVE[3] if y == 3 else OLIVE[2] if y < 6 else OLIVE[1])
    s.rect(11, 3, 23, 6, GUN)
    s.rect(14, 1, 20, 2, GUN)
    s.rect(17, 7, 19, 10, GUN)
    s.rect(12, 7, 13, 8, GUN)
    s.rect(24, 3, 33, 6, OLIVE)
    s.bar(34, 45, 4.5, 0.6, GUN)
    s.px(41, 3, GUN[2])
    s.grime(17, 0.15)
    return s.finish(), (12, 6)


def wpn_hunting_rifle():
    s = Spr(53, 11)
    for x in range(1, 15):
        top = 4 if x > 3 else 3
        bot = 8 if x < 5 else 7 if x < 10 else 6
        for y in range(top, bot + 1):
            s.px(x, y, WOOD[3] if y == top else WOOD[2] if y < bot else WOOD[1])
    s.rect(15, 4, 23, 6, GUN)
    s.rect(14, 1, 25, 2, GUN)
    s.px(14, 1, (120, 140, 150)); s.px(25, 1, (90, 110, 120))
    s.rect(24, 5, 34, 7, WOOD)
    s.bar(24, 50, 5.0, 0.6, GUN)
    s.px(20, 7, GUN[1])
    s.grime(18, 0.15, [(8, 6, 1.4, (70, 50, 36))])
    return s.finish(), (15, 7)


def wpn_flashlight():
    s = Spr(14, 8)
    s.bar(1, 7, 4.0, 1.5, RUBBER)
    s.bar(8, 10, 4.0, 2.0, IRON)
    s.px(11, 2, (224, 220, 180)); s.px(11, 3, (236, 232, 196)); s.px(11, 4, (220, 214, 170)); s.px(11, 5, (190, 184, 150))
    s.grime(19, 0.12)
    return s.finish(), (3, 4)


def wpn_smg():
    s = Spr(26, 11)
    s.rect(1, 3, 5, 4, GUN)                     # folded stock
    s.px(1, 5, GUN[1]); s.px(1, 6, GUN[0])
    s.rect(6, 2, 17, 5, GUN)                    # receiver
    s.rect(9, 6, 10, 10, GUN)                   # magazine
    s.rect(13, 6, 14, 8, GUN)                   # grip
    s.bar(18, 24, 3.5, 0.6, GUN)                # barrel
    s.px(16, 1, GUN[2]); s.px(7, 1, GUN[2])     # sights
    s.grime(21, 0.12)
    return s.finish(), (13, 6)


def wpn_assault_rifle():
    s = Spr(46, 13)
    for x in range(1, 10):
        for y in range(4, 9 if x < 4 else 8):
            s.px(x, y, OLIVE[3] if y == 4 else OLIVE[2] if y < 7 else OLIVE[1])
    s.rect(10, 3, 22, 6, GUN)                   # receiver
    s.rect(11, 1, 21, 2, GUN)                   # carry rail
    for x in (15, 16, 17):                      # curved magazine
        s.rect(x, 7, x, 9 + (x - 15), GUN)
    s.px(18, 11, GUN[0])
    s.rect(12, 7, 13, 9, GUN)                   # grip
    s.rect(23, 3, 31, 6, OLIVE)                 # handguard
    for x in range(24, 31, 2):
        s.px(x, 4, OLIVE[0])
    s.bar(32, 43, 4.5, 0.6, GUN)
    s.px(41, 3, GUN[2]); s.px(43, 4, GUN[3])
    s.grime(22, 0.14)
    return s.finish(), (12, 7)


def wpn_crossbow():
    s = Spr(30, 17)
    for x in range(1, 10):                      # wooden stock
        for y in range(7, 11 if x < 4 else 10):
            s.px(x, y, WOOD[3] if y == 7 else WOOD[2] if y < 9 else WOOD[1])
    s.rect(10, 7, 24, 8, WOOD)                  # rail
    s.rect(12, 9, 13, 11, WOOD_DARK)            # trigger grip
    for k in range(7):                          # limbs (bow) at the front
        s.px(23 - k // 2, 7 - k, STEEL[2]); s.px(23 - k // 2, 8 + k, STEEL[1])
    for k in range(7):                          # string
        s.px(16, 1 + k, (170, 160, 130)); s.px(16, 14 - k, (150, 140, 112))
    s.bar(14, 26, 6.5, 0.5, STEEL)              # bolt
    s.px(27, 6, STEEL[3])
    s.grime(23, 0.14)
    return s.finish(), (12, 9)


def wpn_pipe_shotgun():
    s = Spr(40, 10)
    for x in range(1, 12):                      # plank stock
        for y in range(3, 7):
            s.px(x, y, WOOD_DARK[3] if y == 3 else WOOD_DARK[2] if y < 6 else WOOD_DARK[1])
    s.rect(12, 3, 15, 6, IRON)
    s.bar(16, 37, 4.0, 1.2, STEEL)              # pipe barrel
    for x in (19, 20, 27, 28):                  # tape wraps
        s.bar(x, x, 4.0, 1.6, TAPE)
    s.rect(13, 7, 14, 8, IRON)
    s.grime(24, 0.22, [(30, 4, 1.4, RUST)])
    return s.finish(), (12, 5)


def wpn_spiked_bat():
    arr, grip = wpn_bat()
    s = Spr(arr.shape[1], arr.shape[0])
    s.a[:] = arr
    for x in (25, 29, 33, 37):
        s.px(x, 1, STEEL[3]); s.px(x + 1, 6, STEEL[2])
    return s.a, grip


WEAPONS = {"bat": wpn_bat, "axe": wpn_axe, "hammer": wpn_hammer, "crowbar": wpn_crowbar, "knife": wpn_knife,
           "machete": wpn_machete, "shovel": wpn_shovel, "pipe": wpn_pipe, "spear": wpn_spear,
           "plank_nails": wpn_plank_nails, "frying_pan": wpn_frying_pan, "golf_club": wpn_golf_club,
           "wrench": wpn_wrench, "pistol": wpn_pistol, "revolver": wpn_revolver, "shotgun": wpn_shotgun,
           "rifle": wpn_rifle, "hunting_rifle": wpn_hunting_rifle, "flashlight": wpn_flashlight,
           "smg": wpn_smg, "assault_rifle": wpn_assault_rifle, "crossbow": wpn_crossbow,
           "pipe_shotgun": wpn_pipe_shotgun, "spiked_bat": wpn_spiked_bat,
           "pickaxe": wpn_pickaxe}


def build_weapons():
    os.makedirs(WPN_DIR, exist_ok=True)
    meta = {}
    for name, fn in WEAPONS.items():
        arr, grip = fn()
        Image.fromarray(arr, "RGBA").save(os.path.join(WPN_DIR, name + ".png"))
        meta[name] = {"grip": [int(grip[0]), int(grip[1])]}
    with open(os.path.join(WPN_DIR, "weapons.json"), "w") as fh:
        json.dump(meta, fh, indent=1)
    return meta


# --------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()
    os.makedirs(CHAR_DIR, exist_ok=True)

    sheets, hand = build_sheets(args.verbose)
    body, ovs = sheets["stand"]
    Image.fromarray(body, "RGBA").save(os.path.join(CHAR_DIR, "body_stand.png"))
    for o, a in ovs.items():
        Image.fromarray(a, "RGBA").save(os.path.join(CHAR_DIR, f"{o}_stand.png"))
    body, ovs = sheets["ground"]
    Image.fromarray(body, "RGBA").save(os.path.join(CHAR_DIR, "body_ground.png"))
    for o, a in ovs.items():
        Image.fromarray(a, "RGBA").save(os.path.join(CHAR_DIR, f"{o}_ground.png"))

    meta = {
        "stand": {"frame": list(STAND_FRAME), "anchor": list(STAND_ANCHOR), "anims": anim_table(STAND_ANIMS)},
        "ground": {"frame": list(GROUND_FRAME), "anchor": list(GROUND_ANCHOR), "anims": anim_table(GROUND_ANIMS)},
        "hand": hand,
    }
    with open(os.path.join(CHAR_DIR, "characters.json"), "w") as fh:
        json.dump(meta, fh, separators=(",", ":"))
    build_weapons()
    print("characters + weapons written to", os.path.relpath(CHAR_DIR, ROOT), "and", os.path.relpath(WPN_DIR, ROOT))


if __name__ == "__main__":
    main()
