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
left as a smooth shade level (0..4, the old 5 bands made continuous).
Overlays (hair, beard, cap, backpack) are ray-cast in the same pass and kept
only where they beat the body's depth.

HD (v0.6): every PNG holds HD x HD texels per logical pixel (HD = 2). Frame
sizes, anchors, hand points and weapon grips in the JSON stay in logical
pixels; the game shows the sheets at their logical size (Data.tex,
assets/sprites/hd.json). The animation fit search runs at 1x (fast) and the
chosen fit is then rendered at HD.

Packed sheets (v0.6): a frame holds a figure in a fraction of its cell (an
overlay such as hair fills ~2% of the sheet), so every sheet is written
packed: each frame is cropped to its content plus 1 px, identical crops are
stored once, and the crops are shelf-packed. characters.json "layers" gives,
per sheet file and per frame (index dir * cols + col), [x, y, w, h, ox, oy]:
the crop's rect in the packed PNG and its position inside the frame, all in
logical pixels (w = 0: nothing to draw in that frame).

Body pixel encoding (contract 3.2): R = shade, G = part_id*16+8,
B = low-frequency dirt/gore noise fixed to the body surface, A = 0/255.
Overlays: R=G=B grey shade, A = 0/255.

Contract fit: the stand frame leaves 11 px below the anchor and the ground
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

import char_overlays as OV
import char_shells as SH
import char_carnaval as CV      # v0.9.0 carnival costumes (registers overlays)

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CHAR_DIR = os.path.join(ROOT, "assets", "sprites", "characters")
WPN_DIR = os.path.join(ROOT, "assets", "sprites", "weapons")

# --------------------------------------------------------------------------
# Contract constants (asset-contract.md section 3.1)
# --------------------------------------------------------------------------
STAND_FRAME = (48, 78)   # 72 before v0.5.3: 6 px more below the feet for a full stride
STAND_ANCHOR = (24, 66)
GROUND_FRAME = (96, 72)
GROUND_ANCHOR = (48, 56)
N_DIRS = 8

# (name, frame count, fps) in column order. The game reads each animation's
# columns from characters.json ("start", "count"), so counts can change.
STAND_ANIMS = [("idle", 6, 4), ("walk", 8, 12), ("sneak", 6, 9), ("attack", 4, 10),
               ("aim", 2, 8), ("reload", 2, 3), ("push", 3, 10), ("hit", 2, 8),
               ("dodge", 2, 8), ("zwalk", 8, 8), ("zattack", 4, 8), ("run", 8, 14),
               ("ride", 2, 2)]

# Stride of the locomotion cycles (metres the stance foot travels under the
# body, per foot): the game plays each cycle at (ground speed / "speed") so
# the feet do not skate. See LOCOMOTION_SPEED below.
WALK_STRIDE = 0.31
SNEAK_STRIDE = 0.18
RUN_STRIDE = 0.34
RUN_STANCE = 0.25        # a foot is on the ground while sin(phase) > this
SNEAK_PHASE = math.pi / 4   # the sneak cycle starts an eighth of a cycle in
ZWALK_LEAD_STRIDE = 0.22    # the zombie's good leg
ZWALK_DRAG_STRIDE = 0.11    # the leg it drags
GROUND_ANIMS = [("fall", 4, 6), ("crawl", 4, 5)]


# part ids (contract 3.2)
P_HEAD, P_FACE, P_TORSO, P_UARM, P_FARM, P_HAND = 1, 2, 3, 4, 5, 6
P_HIPS, P_THIGH, P_SHIN, P_FOOT, P_OUTLINE = 7, 8, 9, 10, 11

# texels per logical pixel in every PNG this script writes (see the doc above)
HD = 2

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

# Body build per sex (v0.7). The head, neck chain and height are the same for
# both, so every head overlay (hair, beard, hats, glasses, masks) fits both
# bodies; torso gear (vests, scarves, belts, backpacks) is drawn per sex.
BUILD = {
    # v0.7.2: the user's reference body - a smooth V-shaped torso with
    # sloping shoulders and a visible neck, narrow hips, full upper thighs
    # tapering to slim calves, thin arms. "torso" = keyframes (z, half width,
    # depth radius, forward offset) in the torso frame, see OV.torso_caps;
    # the older keys stay for the gear that is shaped around them.
    "m": dict(torso=[(0.02, 0.1, 0.064, 0.0), (0.1, 0.09, 0.058, 0.004), (0.18, 0.098, 0.062, 0.008),
                     (0.25, 0.112, 0.068, 0.012), (0.31, 0.12, 0.07, 0.012), (0.352, 0.126, 0.062, 0.0),
                     (0.38, 0.116, 0.048, -0.01), (0.398, 0.07, 0.036, -0.012)],
              shoulder_x=0.116, shoulder_z=0.37, hip_x=0.064, sh_half=0.1, sh_r=0.048, chest_half=0.05,
              chest_r=0.074, up_half=0.08, up_r=0.064, waist_y=0.042, waist_r=(0.064, 0.058), pel_half=0.038,
              pel_r=0.064, pel_s=0.05, arm=0.86, hand=0.92, thigh_r=(0.064, 0.043), shin_r=(0.043, 0.03),
              foot=0.92, neck_r=(0.042, 0.039), bust=None),
    "f": dict(torso=[(0.02, 0.108, 0.064, 0.0), (0.1, 0.084, 0.054, 0.004), (0.18, 0.09, 0.056, 0.006),
                     (0.25, 0.1, 0.062, 0.008), (0.31, 0.106, 0.064, 0.008), (0.35, 0.11, 0.056, 0.0),
                     (0.374, 0.1, 0.044, -0.01), (0.392, 0.06, 0.033, -0.012)],
              shoulder_x=0.104, shoulder_z=0.364, hip_x=0.068, sh_half=0.086, sh_r=0.042, chest_half=0.042,
              chest_r=0.066, up_half=0.07, up_r=0.058, waist_y=0.038, waist_r=(0.058, 0.05), pel_half=0.048,
              pel_r=0.07, pel_s=0.06, arm=0.78, hand=0.86, thigh_r=(0.066, 0.042), shin_r=(0.042, 0.029),
              foot=0.86, neck_r=(0.037, 0.034), bust=((0.054, 0.046, 0.285), 0.048)),
}
SEXES = ("m", "f")
OV.BUILD = BUILD
SH.BUILD = BUILD

# Pattern coordinates (v0.7): every body texel stores where it sits on its
# part, so the palette shader can draw plaid, camo, stripes, bands, an open
# jacket front, boots over trousers, a cropped top... with one sheet.
#   u = 0..15 around the part (8 = front, 4/12 = sides, 0 = back)
#   v = 0..15 along the part, from its v0 end to its v1 end (bone-local up,
#       metres; feet use the height above the ground)
#   Feet (v0.7.1) run 0..0.32 m above the ground, so a boot shaft (drawn as
#   foot, see char_shells) has room: the bare foot ends near v 6.
PART_V = {3: (0.0, 0.45), 4: (0.0, 0.28), 5: (0.0, 0.25), 6: (0.0, 0.08), 7: (-0.08, 0.17),
          8: (0.0, 0.43), 9: (0.0, 0.42), 10: (0.0, 0.32), 1: (-0.04, 0.24)}
PART_V.update(SH.EXTRA_V)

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

    def __init__(self, pose, d, k=1.0, twist=0.0, sex="m"):
        bd = BUILD[sex]
        self.sex = sex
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
        for ta, tb, tr in OV.torso_caps(bd):
            pr.capsule(torso.pt(ta), torso.pt(tb), tr, tr, P_TORSO, B_TORSO)
        if bd["bust"] is not None:
            (bf, br, bu), brad = bd["bust"]
            for s in (-1.0, 1.0):
                pr.sphere(torso.pt((bf, s * br, bu)), brad, P_TORSO, B_TORSO)
        ph = bd["pel_half"]
        pr.capsule(pelvis.pt((0.0, -ph, 0.03)), pelvis.pt((0.0, ph, 0.03)), bd["pel_r"], bd["pel_r"], P_HIPS, B_PELVIS)
        pr.sphere(pelvis.pt((0.01, 0.0, 0.045)), bd["pel_s"], P_HIPS, B_PELVIS)
        # bridge the hips into the bottom of the torso stack so the waist
        # reads as one smooth form (no "nappy" ridge), v0.7.2
        hw0, hr0 = bd["torso"][0][1], bd["torso"][0][2]
        for bz in (0.055, 0.075, 0.095):
            k = (bz - 0.03) / 0.09
            hw = bd["pel_half"] + bd["pel_r"] + (hw0 - bd["pel_half"] - bd["pel_r"]) * k
            hr = bd["pel_r"] + (hr0 - bd["pel_r"]) * k
            pr.capsule(pelvis.pt((0.004, -(hw - hr), bz)), pelvis.pt((0.004, hw - hr, bz)), hr, hr, P_HIPS, B_PELVIS)

        # --- neck + head (part 1)
        pr.capsule(neck.pt((0.0, 0.0, -0.03)), neck.pt((0.012, 0.0, 0.09)), bd["neck_r"][0], bd["neck_r"][1], P_HEAD, B_NECK)
        pr.capsule(hc.pt((-0.006, 0.0, -0.01)), hc.pt((-0.01, 0.0, 0.026)), 0.084, 0.084, P_HEAD, B_HEAD)
        pr.capsule(hc.pt((0.02, 0.0, -0.04)), hc.pt((0.026, 0.0, -0.066)), 0.058, 0.052, P_HEAD, B_HEAD)
        for s in (-1.0, 1.0):
            pr.sphere(hc.pt((-0.012, s * 0.079, -0.008)), 0.019, P_HEAD, B_HEAD)

        # --- arms
        self.grip = None
        self.wdir = None
        self.hand_r_prims = (0, 0)
        for side_name, s in (("R", 1.0), ("L", -1.0)):
            spec = pose["hands"][side_name]
            shoulder = torso.pt((-0.012, s * bd["shoulder_x"], bd["shoulder_z"]))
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
            am, hm = bd["arm"], bd["hand"]
            pr.sphere(shoulder + torso.vec((0.0, s * 0.004, -0.004)), 0.044 * am, P_UARM, bu)
            pr.capsule(shoulder, elbow, 0.046 * am, 0.039 * am, P_UARM, bu)
            pr.capsule(elbow, wrist, 0.038 * am, 0.03 * am, P_FARM, bf)
            n0 = len(pr.r)
            pr.capsule(wrist + 0.008 * hdir, wrist + 0.07 * hdir, 0.034 * hm, 0.028 * hm, P_HAND, bh)
            if s > 0:
                self.hand_r_prims = (n0, len(pr.r))
                self.grip = wrist + 0.04 * hdir

        # --- legs
        for side_name, s in (("R", 1.0), ("L", -1.0)):
            spec = pose["feet"][side_name]
            fp = spec["p"]
            hip = pelvis.pt((0.0, s * bd["hip_x"], 0.0))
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
            fm = bd["foot"]
            pr.capsule(hip, knee, bd["thigh_r"][0], bd["thigh_r"][1], P_THIGH, bt)
            pr.capsule(knee, ankle2, bd["shin_r"][0], bd["shin_r"][1], P_SHIN, bs)
            pr.capsule(ff.pt(heel_l), ff.pt(mid_l), 0.036 * fm, 0.038 * fm, P_FOOT, bfoot)
            pr.capsule(ff.pt(mid_l), ff.pt(toe_l), 0.038 * fm, 0.03 * fm, P_FOOT, bfoot)

        self.bones = bones
        self.prims = pr

    # ---------------------------------------------------------------- decals
    def face_decals(self):
        """(head-local point, part, R, outward normal) for the face features."""
        hc = self.hc
        dec = []
        for s in (-1.0, 1.0):
            dec.append((hc.pt((0.073, s * 0.031, -0.004)), P_FACE, 20))
        if self.pose["mouth"]:
            dec.append((hc.pt((0.08, 0.0, -0.062)), P_FACE, 36))
            dec.append((hc.pt((0.076, 0.0, -0.085)), P_FACE, 36))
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


def _level(inten):
    """Smooth shade level 0..4: the continuous form of the old 5 bands."""
    return np.clip((inten - 0.2) / 0.155 - 0.5, 0.0, 4.0)


def _decal_idx(c, lo, n, hd):
    """Texels whose sample lies in [c - 0.5, c + 0.5): a 1-logical-px decal."""
    i0 = int(math.ceil((c - lo) * hd - 0.5 - 1e-9))
    return [i for i in range(i0, i0 + hd) if 0 <= i < n]


def _qpx(v, hd):
    """Logical coordinate rounded to the texel grid; an int when whole."""
    r = round(v * hd) / hd
    return int(r) if r == int(r) else r


class Grid:
    """Texel grid over a rectangle of screen space (logical px, origin = the
    character's feet). Texel i samples logical u = umin + (i + 0.5) / hd - 0.5."""

    def __init__(self, umin, umax, vmin, vmax, hd):
        self.umin, self.vmin, self.hd = int(umin), int(vmin), hd
        self.nx, self.ny = (int(umax) - int(umin) + 1) * hd, (int(vmax) - int(vmin) + 1) * hd
        uu, vv = np.meshgrid(self.umin + (np.arange(self.nx) + 0.5) / hd - 0.5,
                             self.vmin + (np.arange(self.ny) + 0.5) / hd - 0.5)
        u, v = uu.ravel(), vv.ravel()
        self.p0 = np.stack([(u / 32.0 + v / 16.0) * 0.5, (v / 16.0 - u / 32.0) * 0.5, np.zeros_like(u)], 1)
        self.p0d = self.p0 @ VIEW

    @staticmethod
    def frame(frame_size, anchor, hd):
        return Grid(-anchor[0], frame_size[0] - anchor[0] - 1, -anchor[1], frame_size[1] - anchor[1] - 1, hd)


def _ground(C, RAD):
    C = C.copy()
    C[:, 2] = np.maximum(C[:, 2], RAD * 0.85)        # never below the ground
    return C


def screen_bounds(C, RAD, margin=3):
    cs = np.stack([32.0 * (C[:, 0] - C[:, 1]), 16.0 * (C[:, 0] + C[:, 1]) - 32.0 * C[:, 2]], 1)
    return (int(math.floor(np.min(cs[:, 0] - RAD * PX_X))) - margin, int(math.ceil(np.max(cs[:, 0] + RAD * PX_X))) + margin,
            int(math.floor(np.min(cs[:, 1] - RAD * PX_Y))) - margin, int(math.ceil(np.max(cs[:, 1] + RAD * PX_Y))) + margin)


def _cast(p0, p0d, C, RAD):
    cd = C @ VIEW
    b = p0d[:, None] - cd[None, :]
    disc = b * b - ((p0 ** 2).sum(1)[:, None] - 2.0 * (p0 @ C.T) + (C ** 2).sum(1)[None, :]) + (RAD ** 2)[None, :]
    hit = disc >= 0.0
    sq = np.sqrt(np.where(hit, disc, 0.0))
    return hit, sq, cd, np.where(hit, cd[None, :] + sq, -np.inf)


def raster_body(pup, G):
    """Ray-cast the puppet's body on grid G. Returns the encoded channels
    (texel arrays ny x nx), the front depth map and the hand info."""
    C, RAD, PART, _LAYER, BONE, _CLIP = pup.prims.arrays()
    C = _ground(C, RAD)
    hd, nx, ny = G.hd, G.nx, G.ny
    umin, vmin = G.umin, G.vmin
    p0, p0d = G.p0, G.p0d
    hit, sq, cd, depth = _cast(p0, p0d, C, RAD)

    bo = np.array([bn.o for bn in pup.bones])
    ba = np.array([bn.A for bn in pup.bones])
    a = np.argmax(depth, axis=1)
    best = depth[np.arange(len(a)), a]
    win = a
    bvalid = np.isfinite(best)
    hp = p0 + (np.where(bvalid, best, 0.0) - p0d)[:, None] * VIEW
    n = (hp - C[win]) / RAD[win][:, None]
    flip = (n @ VIEW) < 0.0
    n[flip] *= -1.0
    # soft-union normals: blend normals of all same-group body spheres near the
    # front surface so capsule junctions do not quantise into dark creases
    gid = np.array(BONE_GROUP)[BONE]
    same = gid[None, :] == gid[win][:, None]
    wgt = np.where(np.isfinite(depth) & same & bvalid[:, None],
                   np.exp(np.clip((depth - np.where(bvalid, best, 0.0)[:, None]) / 0.018, -30.0, 0.0)), 0.0)
    wgt = wgt / RAD[None, :]
    tsub = np.where(np.isfinite(depth), depth, 0.0) - p0d[:, None]
    s0 = wgt.sum(1)
    s1 = (wgt * tsub).sum(1)
    nsm = p0 * s0[:, None] + VIEW[None, :] * s1[:, None] - wgt @ C
    nl = np.linalg.norm(nsm, axis=1)
    ok = bvalid & (nl > 1e-9)
    n = np.where(ok[:, None], nsm / np.where(ok, nl, 1.0)[:, None], n)
    valid = bvalid.reshape(ny, nx)
    part = np.where(bvalid, PART[win], 0).reshape(ny, nx)
    bone = BONE[win]
    dep = np.where(bvalid, best, -np.inf).reshape(ny, nx)

    # ---- lighting
    lam = np.clip(n @ LIGHT, 0.0, None)
    inten = 0.30 + 0.62 * lam + 0.08 * np.clip(n[:, 2], 0.0, None)
    inten *= 0.93 + 0.07 * np.clip(hp[:, 2] / 0.5, 0.0, 1.0)          # ground occlusion
    # the reference face is evenly lit: lift the underside of the head
    headp = PART[win] == P_HEAD
    inten = np.where(headp, np.maximum(inten, 0.62), inten)
    band = _level(inten)

    # ---- bone-local coordinates (for details, pattern coordinates and dirt noise)
    loc = np.einsum("pi,pij->pj", hp - bo[bone], ba[bone])
    partf = part.ravel()
    noise = 0.65 * vnoise3(loc * 9.0 + partf[:, None] * 7.31, 11) + 0.35 * vnoise3(loc * 21.0 + partf[:, None] * 3.17, 23)
    nval = np.clip((noise - 0.5) * 2.6 * 127.0 + 128.0, 0, 255).astype(np.int32)
    # pattern coordinates (see PART_V)
    ang = np.arctan2(loc[:, 1], loc[:, 0])
    u4 = np.mod(np.floor(ang / (2.0 * math.pi) * 16.0 + 8.0), 16).astype(np.int32)
    v0 = np.zeros(len(partf))
    v1 = np.ones(len(partf))
    for pid, (lo, hi) in PART_V.items():
        sel = partf == pid
        v0[sel], v1[sel] = lo, hi
    zz = np.where(partf == P_FOOT, hp[:, 2], loc[:, 2])
    v4 = np.clip(np.floor((zz - v0) / (v1 - v0) * 16.0), 0, 15).astype(np.int32)

    # ---- details in R
    sole = (partf == P_FOOT) & (hp[:, 2] < 0.022)
    band[sole] = np.maximum(band[sole] - 2, 0)
    # No shirt creases, trouser hems or buckle here: the same body is bare skin,
    # underwear or any garment, so those come from the garment patterns.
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

    rval = np.rint(np.interp(band, np.arange(5), R_LEVELS)).astype(np.int32)
    for pos, pid, rv in pup.face_decals():
        nrm_out = nrm(pos - pup.hc.o)
        if np.dot(nrm_out, VIEW) < 0.18:
            continue
        sp = project(pos)
        bone2 = bone.reshape(ny, nx)
        for iy in _decal_idx(sp[1], vmin, ny, hd):
            for ix in _decal_idx(sp[0], umin, nx, hd):
                if part[iy, ix] == P_HEAD and abs(dep[iy, ix] - float(pos @ VIEW)) < 0.04 and \
                        bone2[iy, ix] == B_HEAD:
                    part[iy, ix] = pid
                    rval[iy, ix] = rv

    outline = dilate4(valid) & ~valid
    part = np.where(outline, P_OUTLINE, part)
    rval = np.where(outline, R_OUTLINE, rval)
    gval = np.where(outline, P_OUTLINE * 16 + 8, part * 16 + u4.reshape(ny, nx))
    bval = np.where(outline, 128, v4.reshape(ny, nx) * 16 + (nval.reshape(ny, nx) >> 4))

    res = {"part": part, "r": rval, "g": gval, "b": bval, "dep": dep, "valid": valid}

    # ---- hand info
    g = pup.grip
    s0 = project(g)
    s1 = project(g + 0.4 * pup.wdir)
    angd = math.degrees(math.atan2(s1[1] - s0[1], s1[0] - s0[0])) % 360.0
    hview = np.array([1.0, 1.0, 0.0]) / math.sqrt(2.0)       # horizontal "towards camera"
    torso_d = float(pup.torso.pt((0.0, 0.0, 0.22)) @ hview)
    behind = float(g @ hview) < torso_d - 0.03
    h0, h1 = pup.hand_r_prims
    hand_hit = np.any(hit[:, h0:h1], axis=1)
    if hand_hit.any():
        vis = bvalid & (win >= h0) & (win < h1)
        occluders = hand_hit & ~vis & bvalid
        occ_other = occluders & (np.array(BONE_GROUP)[bone] != G_ARM_R)
        if occ_other.sum() > 0.6 * hand_hit.sum():
            behind = True
    res["hand"] = [_qpx(s0[0], hd), _qpx(s0[1], hd), int(round(angd)) % 360, int(behind)]
    return res


def body_overflow(pup, frame_size, anchor):
    """Logical px the body (with its outline) leaves the frame by, at 1x."""
    C, RAD = pup.prims.arrays()[:2]
    C = _ground(C, RAD)
    u0, u1, v0, v1 = screen_bounds(C, RAD)
    G = Grid(u0, u1, v0, v1, 1)
    vis = raster_body(pup, G)["part"] > 0
    ys, xs = np.nonzero(vis)
    if len(xs) == 0:
        return 0
    fx = xs + G.umin + anchor[0]
    fy = ys + G.vmin + anchor[1]
    return int(max(0, -fx.min(), fx.max() - (frame_size[0] - 1), -fy.min(), fy.max() - (frame_size[1] - 1)))


def _nb_take(vals, m):
    """For every texel, the value of a 4-neighbour inside mask [param m]
    (left, right, up, down - first found), else 0."""
    out = np.zeros_like(vals)
    got = np.zeros(m.shape, dtype=bool)
    for dy, dx in ((0, -1), (0, 1), (-1, 0), (1, 0)):
        sv = np.roll(vals, (dy, dx), axis=(0, 1))
        sm = np.roll(m, (dy, dx), axis=(0, 1))
        if dy == -1:
            sm[-1, :] = False
        if dy == 1:
            sm[0, :] = False
        if dx == -1:
            sm[:, -1] = False
        if dx == 1:
            sm[:, 0] = False
        take = sm & ~got
        out = np.where(take, sv, out)
        got |= sm
    return out


# Print maps (v0.7.1): where a garment's print image goes. Torso shells map
# the front of the torso (torso-local r +-0.16 m, z 0..0.42 m) and leg shells
# the front of both thighs (wearer's right thigh in x 0..0.5, left in
# 0.5..1, each thigh-local r +-0.09 m, z 0..0.43 m from the hip).
PRINT_TORSO = (0.16, 0.42)
PRINT_THIGH = (0.09, 0.43)


def print_coords(region, part, loc, bone):
    """(x, y, mask) in 0..1 of the print image for shell texels."""
    x = np.zeros(len(part))
    y = np.zeros(len(part))
    sel = np.zeros(len(part), dtype=bool)
    if region == "torso":
        hw, hh = PRINT_TORSO
        sel = (part == P_TORSO) & (loc[:, 0] > -0.01)
        x = (hw - loc[:, 1]) / (2.0 * hw)
        y = (hh - loc[:, 2]) / hh
    elif region == "legs":
        hw, hh = PRINT_THIGH
        sel = (part == P_THIGH) & (loc[:, 0] > -0.005)
        right = bone == B_THIGH_R
        xl = (hw + loc[:, 1]) / (2.0 * hw)
        x = np.where(right, xl * 0.5, 0.5 + xl * 0.5)
        y = loc[:, 2] / hh
    sel &= (x >= 0.0) & (x <= 1.0) & (y >= 0.0) & (y <= 1.0)
    return np.clip(x, 0.0, 1.0), np.clip(y, 0.0, 1.0), sel


def raster_shell(spec, pup, G):
    """Ray-cast a clothing shell (char_shells) together with the body on grid
    G and keep the texels where the shell is in front. They are encoded like
    the body (R shade, G part * 16 + u, B v * 16 + n). The ring around the
    shell's silhouette is outline (part 11) whose G low nibble and B high
    nibble name the part and v of the shell texel it borders, so the game
    hides it together with that texel. Returns (x0, y0, arrays) or None."""
    sp = Prims()
    spec["build"](sp, pup, PART_V)
    if not sp.r:
        return None
    Cs, Rs, Ps, _Ls, Bs, _Cl = sp.arrays()
    Cb, Rb, Pb, _Lb, Bb, _Cb = pup.prims.arrays()
    RAD = np.concatenate([Rb, Rs])
    C = _ground(np.concatenate([Cb, Cs]), RAD)
    PART = np.concatenate([Pb, Ps])
    BONE = np.concatenate([Bb, Bs])
    LAY = np.concatenate([np.zeros(len(Rb), dtype=np.int32), np.ones(len(Rs), dtype=np.int32)])
    hd = G.hd
    u0, u1, v0, v1 = screen_bounds(_ground(Cs, Rs), Rs, 2)
    x0, x1 = max(0, (u0 - G.umin) * hd), min(G.nx, (u1 - G.umin + 1) * hd)
    y0, y1 = max(0, (v0 - G.vmin) * hd), min(G.ny, (v1 - G.vmin + 1) * hd)
    if x1 <= x0 or y1 <= y0:
        return None
    w, h = x1 - x0, y1 - y0
    ys, xs = np.mgrid[y0:y1, x0:x1]
    idx = (ys * G.nx + xs).ravel()
    p0, p0d = G.p0[idx], G.p0d[idx]
    hit, sq, cd, depth = _cast(p0, p0d, C, RAD)
    a = np.argmax(depth, axis=1)
    best = depth[np.arange(len(a)), a]
    valid = np.isfinite(best)
    win_shell = valid & (LAY[a] == 1)
    if not win_shell.any():
        return None
    hp = p0 + (np.where(valid, best, 0.0) - p0d)[:, None] * VIEW
    n = (hp - C[a]) / RAD[a][:, None]
    n[(n @ VIEW) < 0.0] *= -1.0
    gid = np.array(BONE_GROUP)[BONE]
    same = (gid[None, :] == gid[a][:, None]) & (LAY[None, :] == 1)
    wgt = np.where(np.isfinite(depth) & same & valid[:, None],
                   np.exp(np.clip((depth - np.where(valid, best, 0.0)[:, None]) / 0.018, -30.0, 0.0)), 0.0)
    wgt = wgt / RAD[None, :]
    tsub = np.where(np.isfinite(depth), depth, 0.0) - p0d[:, None]
    s0 = wgt.sum(1)
    s1 = (wgt * tsub).sum(1)
    nsm = p0 * s0[:, None] + VIEW[None, :] * s1[:, None] - wgt @ C
    nl = np.linalg.norm(nsm, axis=1)
    ok = win_shell & (nl > 1e-9)
    n = np.where(ok[:, None], nsm / np.where(ok, nl, 1.0)[:, None], n)
    lam = np.clip(n @ LIGHT, 0.0, None)
    inten = 0.30 + 0.62 * lam + 0.08 * np.clip(n[:, 2], 0.0, None)
    inten *= 0.86 + 0.14 * np.clip(hp[:, 2] / 0.5, 0.0, 1.0)
    band = _level(inten).astype(float)

    bo = np.array([bn.o for bn in pup.bones])
    ba = np.array([bn.A for bn in pup.bones])
    bone = BONE[a]
    loc = np.einsum("pi,pij->pj", hp - bo[bone], ba[bone])
    part = np.where(valid, PART[a], 0)
    noise = 0.65 * vnoise3(loc * 9.0 + part[:, None] * 7.31, 11) + 0.35 * vnoise3(loc * 21.0 + part[:, None] * 3.17, 23)
    nval = np.clip((noise - 0.5) * 2.6 * 127.0 + 128.0, 0, 255).astype(np.int32)
    ang = np.arctan2(loc[:, 1], loc[:, 0])
    u4 = np.mod(np.floor(ang / (2.0 * math.pi) * 16.0 + 8.0), 16).astype(np.int32)
    lo = np.zeros(len(part))
    hi = np.ones(len(part))
    for pid, (l0, l1) in PART_V.items():
        sel = part == pid
        lo[sel], hi[sel] = l0, l1
    zz = np.where(part == P_FOOT, hp[:, 2], loc[:, 2])
    v4 = np.clip(np.floor((zz - lo) / (hi - lo) * 16.0), 0, 15).astype(np.int32)
    sole = (part == P_FOOT) & (hp[:, 2] < 0.02)
    band[sole] = np.maximum(band[sole] - 1, 0)
    if spec.get("post") is not None:
        band = spec["post"](part, loc, v4, band)

    m = win_shell.reshape(h, w)
    band = band.reshape(h, w)
    part2 = part.reshape(h, w)
    dep = np.where(valid, best, -np.inf).reshape(h, w)
    grp = np.where(m, gid[a].reshape(h, w), -1)
    # edges: shell texels next to texels that are not shell (the body in front,
    # the end of a sleeve, empty space) and sleeves in front of the torso
    nbm = neighbours4(m, False)
    edge = m & np.any([~q for q in nbm], axis=0)
    for qd, qg in zip(neighbours4(dep, -np.inf), neighbours4(grp, -1)):
        edge |= m & (qg >= 0) & (qg != grp) & (qd > dep + 0.045)
    band = np.where(edge, np.maximum(band - 1, 0), band)
    rval = np.rint(np.interp(band, np.arange(5), R_LEVELS)).astype(np.int32)
    gval = part2 * 16 + u4.reshape(h, w)
    bval = v4.reshape(h, w) * 16 + (nval.reshape(h, w) >> 4)
    ring = dilate4(m) & ~m & ~valid.reshape(h, w)
    nb_part = _nb_take(part2, m)
    nb_v = _nb_take(v4.reshape(h, w), m)
    rval = np.where(ring, R_OUTLINE, rval)
    gval = np.where(ring, P_OUTLINE * 16 + nb_part, gval)
    bval = np.where(ring, nb_v * 16 + 8, bval)
    alpha = m | ring
    out = {"r": rval, "g": gval, "b": bval, "a": alpha}
    px, py, psel = print_coords(spec["region"], part, loc, bone)
    pm = m & psel.reshape(h, w)
    if pm.any():
        out["print"] = {"r": np.rint(px * 255.0).astype(np.int32).reshape(h, w),
                        "g": np.rint(py * 255.0).astype(np.int32).reshape(h, w),
                        "b": np.where(edge, rval, rval), "a": pm}
    return x0, y0, out


def raster_overlay(spec, pup, G, dep, body_mask):
    """Ray-cast one overlay (hair, hat, vest...) on grid G against the body
    front depth [param dep]. Returns (x0, y0, arrays) for the texel window it
    covers: R shade, G sub-part, B height code, alpha - or None."""
    pr = Prims()
    spec["build"](pr, pup)
    if not pr.r:
        return None
    C, RAD, SUB, _L, _BONE, CLIP = pr.arrays()
    C = _ground(C, RAD)
    hd = G.hd
    u0, u1, v0, v1 = screen_bounds(C, RAD, 2)
    x0, x1 = max(0, (u0 - G.umin) * hd), min(G.nx, (u1 - G.umin + 1) * hd)
    y0, y1 = max(0, (v0 - G.vmin) * hd), min(G.ny, (v1 - G.vmin + 1) * hd)
    if x1 <= x0 or y1 <= y0:
        return None
    w, h = x1 - x0, y1 - y0
    ys, xs = np.mgrid[y0:y1, x0:x1]
    idx = (ys * G.nx + xs).ravel()
    p0, p0d = G.p0[idx], G.p0d[idx]
    hit, sq, cd, depth = _cast(p0, p0d, C, RAD)
    frames = {"head": pup.hc, "torso": pup.torso, "pelvis": pup.pelvis}
    for j in np.nonzero(CLIP)[0]:
        sel = np.nonzero(hit[:, j])[0]
        if len(sel) == 0:
            continue
        fname, pred = OV.CLIPS[int(CLIP[j])]
        F = frames[fname]
        res = np.full(len(sel), -np.inf)
        for sign in (-1.0, 1.0):          # back hit first, front hit overrides
            dd = cd[j] + sign * sq[sel, j]
            hpp = p0[sel] + (dd - p0d[sel])[:, None] * VIEW
            loc = (hpp - F.o) @ F.A
            okk = pred(loc[:, 0], loc[:, 1], loc[:, 2])
            res = np.where(okk, dd, res)
        depth[sel, j] = res
    a = np.argmax(depth, axis=1)
    best = depth[np.arange(len(a)), a]
    valid = np.isfinite(best)
    if not valid.any():
        return None
    hp = p0 + (np.where(valid, best, 0.0) - p0d)[:, None] * VIEW
    nv = (hp - C[a]) / RAD[a][:, None]
    flip = (nv @ VIEW) < 0.0
    nv[flip] *= -1.0
    dwin = dep[y0:y1, x0:x1].ravel()
    m = valid & (best > dwin + 0.004)
    lam = np.clip(nv @ LIGHT, 0.0, None)
    it = 0.30 + 0.62 * lam + 0.08 * np.clip(nv[:, 2], 0.0, None)
    ob = _level(it)
    F = frames[spec.get("frame", "head")]
    loc = (hp - F.o) @ F.A
    hloc = (hp - pup.hc.o) @ pup.hc.A
    sub = SUB[a].astype(np.int32)
    if spec.get("post") is not None:
        sub, ob = spec["post"](loc, sub, ob)
    if spec.get("strands"):
        strand = hash01(np.floor(hloc[:, 0] * 90).astype(np.int64), np.floor(hloc[:, 1] * 60).astype(np.int64),
                        np.floor(hloc[:, 2] * 40).astype(np.int64), np.full(len(hloc), spec.get("seed", 1)))
        ob = np.where(strand > spec.get("strand_thr", 0.72), np.maximum(ob - 1, 0), ob)
    m = m.reshape(h, w)
    ob = ob.reshape(h, w)
    sub = sub.reshape(h, w)
    nbm = neighbours4(m, False)
    border = m & np.any([~q for q in nbm], axis=0)
    ob = np.where(border, np.maximum(ob - 1, 0), ob)
    grey = np.rint(np.interp(ob, np.arange(5), OV_LEVELS)).astype(np.int32)
    out = dilate4(m) & ~m & ~body_mask[y0:y1, x0:x1]
    grey = np.where(out, OV_OUTLINE, grey)
    sub = np.where(out, 7, np.clip(sub, 0, 6))
    hgt = np.clip((hloc[:, 2].reshape(h, w) + 0.35) / 0.6 * 255.0, 0, 255).astype(np.int32)
    alpha = m | out
    if not alpha.any():
        return None
    res = {"r": grey, "g": sub * 32 + 16, "b": hgt, "a": alpha}
    if spec.get("print"):
        px, py, psel = print_coords("torso", np.full(len(sub.ravel()), P_TORSO), loc, None)
        pm = m & psel.reshape(h, w) & (sub == 0)
        if pm.any():
            res["print"] = {"r": np.rint(px * 255.0).astype(np.int32).reshape(h, w),
                            "g": np.rint(py * 255.0).astype(np.int32).reshape(h, w),
                            "b": np.rint(np.interp(ob, np.arange(5), R_LEVELS)).astype(np.int32), "a": pm}
    return x0, y0, res


# --------------------------------------------------------------------------
# Animations (poses are authored in body-local metres/degrees)
# --------------------------------------------------------------------------
def walk_foot(psi, s, lift, toe_up=30.0, heel_up=34.0):
    stance = math.sin(psi) > 1e-6
    lf = 0.0 if stance else lift * max(0.0, -math.sin(psi))
    c = math.cos(psi)
    pitch = toe_up * max(0.0, c) ** 3 - heel_up * max(0.0, -c) ** 1.4
    return {"p": (s * c, 0.105), "lift": lf, "pitch": pitch}


def anim_idle(n=6):
    """Standing still: a slow breath (the chest and head rise about a pixel)
    with a slight shift of weight, so a waiting character is not a statue."""
    out = []
    for i in range(n):
        ph = 2.0 * math.pi * i / n
        b = math.sin(ph)                      # +1 = lungs full
        out.append(make_pose(
            pelvis=(0.0, 0.006 + 0.01 * math.cos(ph), 0.9 + 0.012 * b),
            prot=(0.0, 0.0, 2.0 + 1.2 * math.cos(ph)),
            spine=(0.0, 3.0 - 1.6 * b, -2.0 - 1.0 * math.cos(ph)),
            neck=(0.0, -3.0 + 1.2 * b, 0.0)))
    return out


def anim_walk(n=8):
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
            feet={"L": walk_foot(ph, WALK_STRIDE, 0.1), "R": walk_foot(ph + math.pi, WALK_STRIDE, 0.1)},
            hands=hands))
    return out


def run_foot(psi, s, lift):
    """Running foot: on the ground only while sin(psi) > RUN_STANCE (both feet
    are in the air between steps); the heel kicks up behind, the knee drives
    forward; lands on the forefoot."""
    sn = math.sin(psi)
    c = math.cos(psi)
    lf = 0.0 if sn > RUN_STANCE else lift * min(1.0, (RUN_STANCE - sn) / (1.0 + RUN_STANCE)) ** 0.8
    pitch = 10.0 * max(0.0, c) ** 3 - 55.0 * max(0.0, -c) ** 1.2
    return {"p": (s * c, 0.105), "lift": lf, "pitch": pitch}


def bent_arm(theta, bend, out, hand_out):
    """Hand target and elbow pole for an arm posed by its joint angles, in the
    torso frame: the upper arm hangs `theta` degrees forward of straight down
    (negative = behind), the elbow is bent `bend` degrees forward and sits
    `out` metres to the side; the hand ends `hand_out` metres to the side.
    Posing by angle keeps a bent elbow pointing back and down; an IK target
    alone let it swing up and out ("chicken wing") seen from the side."""
    t = math.radians(theta)
    tb = math.radians(theta + bend)
    elbow = np.array([L_UARM * math.sin(t), out, -L_UARM * math.cos(t)])
    fore = np.array([math.sin(tb), 0.0, -math.cos(tb)])
    hand = elbow + (L_FARM + 0.04) * fore          # 0.04: wrist to palm
    hand[1] = hand_out
    return {"p": tuple(float(x) for x in hand), "pole": tuple(float(x) for x in elbow)}


def anim_run(n=8):
    """Running: leaning forward, elbows bent and pumping against the legs,
    the body lowest at mid-stance and highest in the air between steps."""
    out = []
    for i in range(n):
        ph = 2.0 * math.pi * i / n
        hands = {}
        for side, sg in (("R", 1.0), ("L", -1.0)):
            sw = sg * math.cos(ph)               # +1: this hand forward
            hands[side] = bent_arm(-5.0 + 25.0 * sw, 90.0 + 12.0 * sw, 0.035,
                                   0.03 - 0.05 * max(0.0, sw))
        out.append(make_pose(
            pelvis=(0.0, 0.0, 0.87 + 0.035 * (0.5 + 0.5 * math.cos(2 * ph))),
            prot=(8.0 * math.cos(ph), 4.0, 2.0 * math.sin(ph)),
            spine=(-12.0 * math.cos(ph), 10.0 + 2.0 * math.cos(2 * ph), -2.0 * math.sin(ph)),
            neck=(4.0 * math.cos(ph), -12.0, 0.0),
            feet={"L": run_foot(ph, RUN_STRIDE, 0.22), "R": run_foot(ph + math.pi, RUN_STRIDE, 0.22)},
            hands=hands))
    return out


def anim_sneak(n=6):
    out = []
    for i in range(n):
        ph = 2.0 * math.pi * i / n + SNEAK_PHASE
        hands = {}
        for side, sg in (("R", 1.0), ("L", -1.0)):
            hands[side] = {"p": (0.24 + 0.06 * sg * math.cos(ph), 0.1, -0.36), "pole": (-0.3, 0.9, -0.3)}
        out.append(make_pose(
            pelvis=(-0.05, 0.0, 0.72 - 0.015 * abs(math.sin(ph))),
            prot=(5.0 * math.cos(ph), 14.0, 0.0), spine=(-6.0 * math.cos(ph), 20.0, 0.0),
            neck=(0.0, -26.0, 0.0),
            feet={"L": dict(walk_foot(ph, SNEAK_STRIDE, 0.07, 10.0, 18.0),
                            p=(SNEAK_STRIDE * math.cos(ph) - 0.02, 0.13)),
                  "R": dict(walk_foot(ph + math.pi, SNEAK_STRIDE, 0.07, 10.0, 18.0),
                            p=(SNEAK_STRIDE * math.cos(ph + math.pi) - 0.02, 0.13))},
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


def anim_zwalk(n=8):
    out = []
    for i in range(n):
        ph = 2.0 * math.pi * i / n
        lf = walk_foot(ph, ZWALK_LEAD_STRIDE, 0.09)
        rf = walk_foot(ph + math.pi, ZWALK_DRAG_STRIDE, 0.02, 4.0, 10.0)
        rf["pitch"] = rf["pitch"] - 22.0        # dragging foot: toes scrape
        rf["p"] = (ZWALK_DRAG_STRIDE * math.cos(ph + math.pi) - 0.04, 0.12)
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


def anim_ride(n=2):
    """Seated on a motorbike: hips on the saddle (about 0.8 m up), knees bent
    forward round the tank, feet on the footpegs and both hands forward on
    the handlebars, the back leaning in a little. The legs hang in the air:
    the bike, drawn with the rider, fills the space below. Two frames: a
    slight bob from the engine."""
    out = []
    for i in range(n):
        bob = 0.006 * i
        out.append(make_pose(
            pelvis=(-0.06, 0.0, 0.80 + bob), prot=(0.0, 16.0, 0.0), spine=(0.0, 8.0, 0.0),
            neck=(0.0, -20.0, 0.0),
            feet={"R": {"p": (0.12, 0.15), "lift": 0.34, "pitch": 0.0, "knee": (1.0, 0.15, 0.4)},
                  "L": {"p": (0.12, 0.15), "lift": 0.34, "pitch": 0.0, "knee": (1.0, 0.15, 0.4)}},
            hands={"R": {"p": (0.44, 0.12, -0.10), "pole": (-0.2, 0.9, -0.5)},
                   "L": {"p": (0.44, 0.12, -0.10), "pole": (-0.2, 0.9, -0.5)}}))
    return out


ANIMS = {"idle": anim_idle, "walk": anim_walk, "run": anim_run, "sneak": anim_sneak, "attack": anim_attack,
         "aim": anim_aim,
         "reload": anim_reload, "push": anim_push, "hit": anim_hit, "dodge": anim_dodge, "zwalk": anim_zwalk,
         "zattack": anim_zattack, "fall": anim_fall, "crawl": anim_crawl, "ride": anim_ride}


# --------------------------------------------------------------------------
# Sheet generation with contract fit
# --------------------------------------------------------------------------
def fit_anim(name, d, poses, frame, anchor, verbose):
    """Spread factor k (and, for falls, a twist) that keeps the male body
    inside the frame; the female body is drawn with the same fit so both
    share every head overlay."""
    def worst_of(tw, k):
        w = 0
        for i, pose in enumerate(poses):
            twist = tw * (0.0, 0.35, 0.75, 1.0)[i] if name == "fall" else 0.0
            w = max(w, body_overflow(Puppet(pose, d, k=float(k), twist=twist), frame, anchor))
        return w

    if name == "fall":
        cands = []
        for tw in (0.0, 25.0, -25.0, 45.0, -45.0, 65.0, -65.0, 90.0, -90.0):
            for k in (1.0, 0.85, 0.7, 0.55):
                cands.append((abs(tw) / 45.0 + (1.0 - k) * 3.0, tw, k))
        cands.sort()
        best = None
        for _, tw, k in cands:
            w = worst_of(tw, k)
            if best is None or w < best[0]:
                best = (w, tw, k)
            if w == 0:
                break
    else:
        w = worst_of(0.0, 1.0)
        best = (w, 0.0, 1.0)
        if w:
            lo, hi = 0.12, 1.0                    # binary search the largest fitting spread
            wlo = worst_of(0.0, lo)
            best = (wlo, 0.0, lo)
            if wlo == 0:
                for _ in range(6):
                    mid = 0.5 * (lo + hi)
                    if worst_of(0.0, mid) == 0:
                        lo, best = mid, (0, 0.0, mid)
                    else:
                        hi = mid
    worst, tw, k = best
    if verbose and (k < 0.999 or tw != 0.0 or worst):
        print(f"  fit {name:8s} d{d}: k={k:.2f} twist={tw:+.0f} overflow={worst}px", flush=True)
    return tw, k


def _body_rgba(res):
    m = res["part"] > 0
    t = np.zeros(m.shape + (4,), dtype=np.uint8)
    t[..., 0] = np.where(m, res["r"], 0)
    t[..., 1] = np.where(m, res["g"], 0)
    t[..., 2] = np.where(m, res["b"], 0)
    t[..., 3] = np.where(m, 255, 0)
    return t


def _overlay_rgba(win, shape):
    if win is None:
        return None
    x0, y0, a = win
    h, w = a["a"].shape
    t = np.zeros(shape + (4,), dtype=np.uint8)
    m = a["a"]
    for c, key in enumerate(("r", "g", "b")):
        t[y0:y0 + h, x0:x0 + w, c] = np.where(m, a[key], 0)
    t[y0:y0 + h, x0:x0 + w, 3] = np.where(m, 255, 0)
    return t


def crop_content(t, fw, fh):
    """Frame RGBA (HD texels) -> (x0, y0, pixels) cropped to its content
    plus 1 logical px on logical-pixel bounds, or None when empty."""
    if t is None:
        return None
    a = t[..., 3] > 0
    if not a.any():
        return None
    ys, xs = np.nonzero(a)
    x0, x1 = max(0, xs.min() // HD - 1), min(fw, xs.max() // HD + 2)
    y0, y1 = max(0, ys.min() // HD - 1), min(fh, ys.max() // HD + 2)
    return int(x0), int(y0), np.ascontiguousarray(t[y0 * HD:y1 * HD, x0 * HD:x1 * HD])


def _pad(a, fill, ext):
    """Frame texel array [param a] grown by ext = (left, right, top, bottom)
    logical px filled with [param fill] (CV.OVERHANG frames)."""
    left, right, top, bottom = ext
    out = np.full((a.shape[0] + (top + bottom) * HD, a.shape[1] + (left + right) * HD), fill, dtype=a.dtype)
    out[top * HD:top * HD + a.shape[0], left * HD:left * HD + a.shape[1]] = a
    return out


def crop_overhang(t, fw, fh, ext):
    """crop_content for a layer drawn on the grown frame: the offsets are
    frame-relative and may be negative (the layer reaches past the frame)."""
    if t is None:
        return None
    a = t[..., 3] > 0
    if not a.any():
        return None
    left, right, top, bottom = ext
    ys, xs = np.nonzero(a)
    x0, x1 = max(0, xs.min() // HD - 1), min(fw + left + right, xs.max() // HD + 2)
    y0, y1 = max(0, ys.min() // HD - 1), min(fh + top + bottom, ys.max() // HD + 2)
    return int(x0 - left), int(y0 - top), np.ascontiguousarray(t[y0 * HD:y1 * HD, x0 * HD:x1 * HD])


# Layer names to render (``--only``); empty = all. A partial run merges its
# sheets into the existing characters.json.
ONLY = []


def _wanted(key):
    return not ONLY or any(key == o or key == o + "_f" or key == "print_" + o or key == "print_" + o + "_f"
                           for o in ONLY)


def render_job(job):
    """One (sheet, animation, direction): both bodies, both hands' grips and
    every overlay, each frame cropped to its content."""
    kind, name, d, frame, anchor, verbose = job
    poses = ANIMS[name]()
    tw, k = fit_anim(name, d, poses, frame, anchor, verbose)
    G = Grid.frame(frame, anchor, HD)
    shape = (G.ny, G.nx)
    # overlays that reach past the frame (tall plumes) are drawn on a grown grid
    ext = CV.OVERHANG
    GE = Grid(-anchor[0] - ext[0], frame[0] - anchor[0] - 1 + ext[1], -anchor[1] - ext[2],
              frame[1] - anchor[1] - 1 + ext[3], HD)
    shape_e = (GE.ny, GE.nx)
    hands = {"m": [], "f": []}
    frames = []
    for i, pose in enumerate(poses):
        twist = tw * (0.0, 0.35, 0.75, 1.0)[i] if name == "fall" else 0.0
        pm = Puppet(pose, d, k=float(k), twist=twist, sex="m")
        pf = Puppet(pose, d, k=float(k), twist=twist, sex="f")
        bm, bf = raster_body(pm, G), raster_body(pf, G)
        hands["m"].append(bm["hand"])
        hands["f"].append(bf["hand"])
        layers = {"body": _body_rgba(bm), "body_f": _body_rgba(bf)} if _wanted("body") else {}
        dep_min = np.minimum(bm["dep"], bf["dep"])
        any_body = bm["valid"] | bf["valid"]
        grown = {}
        for oname, spec in OV.SPECS.items():
            if not _wanted(oname):
                continue
            if spec.get("overhang"):
                if spec["kind"] == "head":
                    grown[oname] = _overlay_rgba(raster_overlay(spec, pm, GE, _pad(dep_min, -np.inf, ext),
                                                                _pad(any_body, False, ext)), shape_e)
                else:
                    for suffix, pup, bres in (("", pm, bm), ("_f", pf, bf)):
                        res = raster_overlay(spec, pup, GE, _pad(bres["dep"], -np.inf, ext),
                                             _pad(bres["valid"], False, ext))
                        grown[oname + suffix] = _overlay_rgba(res, shape_e)
                continue
            if spec["kind"] == "head":
                layers[oname] = _overlay_rgba(raster_overlay(spec, pm, G, dep_min, any_body), shape)
            else:
                for suffix, pup, bres in (("", pm, bm), ("_f", pf, bf)):
                    res = raster_overlay(spec, pup, G, bres["dep"], bres["valid"])
                    layers[oname + suffix] = _overlay_rgba(res, shape)
                    if spec.get("print"):
                        pr_win = None if res is None or "print" not in res[2] else (res[0], res[1], res[2]["print"])
                        layers["print_" + oname + suffix] = _overlay_rgba(pr_win, shape)
        for sname, spec in SH.SHELLS.items():
            if not _wanted("shell_" + sname) and not _wanted(sname):
                continue
            for suffix, pup in (("", pm), ("_f", pf)):
                res = raster_shell(spec, pup, G)
                layers["shell_" + sname + suffix] = _overlay_rgba(res, shape)
                if spec["region"] in ("torso", "legs"):
                    pr_win = None if res is None or "print" not in res[2] else (res[0], res[1], res[2]["print"])
                    layers["print_" + sname + suffix] = _overlay_rgba(pr_win, shape)
        crops = {key: crop_content(t, frame[0], frame[1]) for key, t in layers.items()}
        crops.update({key: crop_overhang(t, frame[0], frame[1], ext) for key, t in grown.items()})
        frames.append(crops)
    return kind, name, d, hands, frames


PACK_PAD = 2          # logical px of empty space between packed crops


def pack_crops(cells):
    """Shelf-pack frame crops (x0, y0, pixels) or None; identical crops are
    stored once. Returns (atlas, frames): frames[i] = [x, y, w, h, ox, oy]
    in logical px ([0, 0, 0, 0, 0, 0] = empty)."""
    crops, frames, seen = [], [], {}
    for c in cells:
        if c is None:
            frames.append(None)
            continue
        x0, y0, px = c
        key = (px.shape, px.tobytes())
        if key not in seen:
            seen[key] = len(crops)
            crops.append(px)
        frames.append((seen[key], x0, y0))
    if not crops:
        return None, [[0, 0, 0, 0, 0, 0] for _ in frames]
    sizes = [(cp.shape[1] // HD + PACK_PAD, cp.shape[0] // HD + PACK_PAD) for cp in crops]
    area = sum(w * h for w, h in sizes)
    width = max([w for w, _ in sizes] + [int(math.ceil(math.sqrt(area) * 1.08))])
    order = sorted(range(len(crops)), key=lambda i: (-sizes[i][1], -sizes[i][0]))
    pos, x, y, shelf = {}, 0, 0, 0
    for i in order:
        w, h = sizes[i]
        if x + w > width:
            x, y, shelf = 0, y + shelf, 0
        pos[i] = (x, y)
        x += w
        shelf = max(shelf, h)
    height = y + shelf
    width, height = (width + 1) // 2 * 2, (height + 1) // 2 * 2
    atlas = np.zeros((height * HD, width * HD, 4), dtype=np.uint8)
    for i, cp in enumerate(crops):
        x, y = pos[i]
        atlas[y * HD:y * HD + cp.shape[0], x * HD:x * HD + cp.shape[1]] = cp
    out = []
    for f in frames:
        if f is None:
            out.append([0, 0, 0, 0, 0, 0])
            continue
        i, ox, oy = f
        cp = crops[i]
        out.append([pos[i][0], pos[i][1], cp.shape[1] // HD, cp.shape[0] // HD, int(ox), int(oy)])
    return atlas, out


def build_sheets(verbose, workers):
    """Renders every job (in parallel) and returns, per sheet kind, the
    frame crops of every layer indexed dir * cols + col, plus hand grips."""
    jobs = []
    starts = {}
    for kind, anims, frame, anchor in (("stand", STAND_ANIMS, STAND_FRAME, STAND_ANCHOR),
                                       ("ground", GROUND_ANIMS, GROUND_FRAME, GROUND_ANCHOR)):
        col = 0
        for name, count, _fps in anims:
            starts[(kind, name)] = (col, count)
            for d in range(N_DIRS):
                jobs.append((kind, name, d, frame, anchor, verbose))
            col += count
    cells = {"stand": {}, "ground": {}}
    hand = {"m": {}, "f": {}}
    if workers > 1:
        import multiprocessing as mp
        with mp.Pool(workers) as pool:
            results = list(pool.imap_unordered(render_job, jobs))
    else:
        results = [render_job(j) for j in jobs]
    for kind, name, d, hands, frames in results:
        col, count = starts[(kind, name)]
        assert len(frames) == count, (name, len(frames))
        cols = sum(c for _, c, _ in (STAND_ANIMS if kind == "stand" else GROUND_ANIMS))
        if kind == "stand":
            for sx in SEXES:
                hand[sx].setdefault(name, [None] * N_DIRS)[d] = hands[sx]
        for i, fr in enumerate(frames):
            idx = d * cols + col + i
            for key, crop in fr.items():
                cells[kind].setdefault(key, {})[idx] = crop
    return cells, hand


def _stance_travel(stance_from):
    """(metres per stride unit the stance foot moves under the body,
    share of the cycle that foot is down) for a foot down while
    sin(phase) > stance_from and placed at stride * cos(phase)."""
    a = math.asin(stance_from)
    return 2.0 * math.cos(a), (math.pi - 2.0 * a) / (2.0 * math.pi)


def _locomotion_speed():
    """Ground speed (m/s = tiles/s) each locomotion cycle is drawn for at
    its own fps: the body covers what a stance foot travels under it while
    that foot is down, twice per cycle. The game divides the real speed by
    this to set the playback rate, so the feet do not skate."""
    out = {}
    for name, count, fps in STAND_ANIMS:
        # The shamble has a long and a short step: the body goes at their mean.
        stride = {"walk": WALK_STRIDE, "sneak": SNEAK_STRIDE, "run": RUN_STRIDE,
                  "zwalk": (ZWALK_LEAD_STRIDE + ZWALK_DRAG_STRIDE) / 2.0}.get(name)
        if stride is None:
            continue
        travel, share = _stance_travel(RUN_STANCE if name == "run" else 0.0)
        cycle = count / float(fps)
        out[name] = round(stride * travel / (share * cycle), 3)
    return out


LOCOMOTION_SPEED = _locomotion_speed()


def _footfalls(name, count):
    """Frame positions (0 <= f < count) where the left and then the right
    foot lands in a locomotion cycle; the game plays a footstep there. A foot
    lands when sin(phase) rises past the stance threshold."""
    stance_from = RUN_STANCE if name == "run" else 0.0
    offset = SNEAK_PHASE if name == "sneak" else 0.0
    f = ((math.asin(stance_from) - offset) / (2.0 * math.pi) * count) % count
    return [round(f, 3), round((f + count / 2.0) % count, 3)]


def anim_table(anims):
    out, col = {}, 0
    for name, count, fps in anims:
        out[name] = {"start": col, "count": count, "fps": fps}
        if name in LOCOMOTION_SPEED:
            out[name]["speed"] = LOCOMOTION_SPEED[name]
            out[name]["steps"] = _footfalls(name, count)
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


def _pal_lerp(pal, ci):
    """Colour at a fractional palette index (0 = darkest .. 3 = lightest)."""
    P = np.asarray(pal, dtype=float)
    ci = np.clip(np.asarray(ci, dtype=float), 0.0, len(P) - 1.0)
    i0 = np.floor(ci).astype(int)
    i1 = np.minimum(i0 + 1, len(P) - 1)
    f = (ci - i0)[..., None]
    return np.rint(P[i0] * (1.0 - f) + P[i1] * f).astype(np.uint8)


class Spr:
    """Weapon sprite authored in logical pixels (w x h) and drawn on an HD x HD
    finer texel grid. Shaded bars and boxes get smooth gradients between the
    palette's 4 tones; px() fills one logical pixel."""

    def __init__(self, w, h, hd=HD):
        self.w, self.h, self.s = w, h, hd
        self.a = np.zeros((h * hd, w * hd, 4), dtype=np.uint8)
        # logical coordinate each texel stands for (texel centres, 1x-compatible)
        self.xf = (np.arange(w * hd) + 0.5) / hd - 0.5
        self.yc = (np.arange(h * hd) + 0.5) / hd          # continuous y of texel centres

    def px(self, x, y, c):
        S = self.s
        if 0 <= x < self.w and 0 <= y < self.h:
            self.a[y * S:(y + 1) * S, x * S:(x + 1) * S, :3] = c[:3]
            self.a[y * S:(y + 1) * S, x * S:(x + 1) * S, 3] = 255

    def clear(self, x, y):
        S = self.s
        self.a[y * S:(y + 1) * S, x * S:(x + 1) * S] = 0

    def bar(self, x0, x1, yc, half, pal, half1=None):
        """Horizontal shaded bar from x0..x1 inclusive, centre yc (float),
        half thickness tapering from half to half1."""
        half1 = half if half1 is None else half1
        S = self.s
        for X in range(max(0, x0 * S), min(self.w * S, (x1 + 1) * S)):
            t = 0.0 if x1 == x0 else min(1.0, max(0.0, (self.xf[X] - x0) / (x1 - x0)))
            hh = half + (half1 - half) * t
            dy = self.yc - yc
            sel = np.nonzero(np.abs(dy) <= hh + 1e-6)[0]
            if len(sel) == 0:
                continue
            rel = (dy[sel] + hh) / (2 * hh + 1e-6)
            ci = np.interp(rel, [0.125, 0.4, 0.675, 0.9], [3.0, 2.0, 1.0, 0.0])
            self.a[sel, X, :3] = _pal_lerp(pal, ci)
            self.a[sel, X, 3] = 255

    def rect(self, x0, y0, x1, y1, pal, shade=True):
        S = self.s
        xa, xb = max(0, x0 * S), min(self.w * S, (x1 + 1) * S)
        for Y in range(max(0, y0 * S), min(self.h * S, (y1 + 1) * S)):
            rel = min(1.0, max(0.0, (self.yc[Y] - 0.5 - y0) / max(1, (y1 - y0))))
            ci = np.interp(rel, [0.1, 0.375, 0.7, 0.925], [3.0, 2.0, 1.0, 0.0]) if shade else 2.0
            self.a[Y, xa:xb, :3] = _pal_lerp(pal, ci)
            self.a[Y, xa:xb, 3] = 255

    def grime(self, seed, amount=0.18, stains=()):
        H, W = self.a.shape[:2]
        ys, xs = np.mgrid[0:H, 0:W]
        n = hash01(xs, ys, np.full_like(xs, seed))
        m = self.a[..., 3] > 0
        dark = m & (n < amount)
        self.a[..., :3][dark] = (self.a[..., :3][dark] * 0.78).astype(np.uint8)
        lx, ly = self.xf[xs], self.yc[ys] - 0.5
        for (cx, cy, r, col) in stains:
            sel = m & ((lx - cx) ** 2 + ((ly - cy) * 1.6) ** 2 <= r * r) & (n < 0.75)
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
        s.clear(17, y)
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
    s = Spr(arr.shape[1] // HD, arr.shape[0] // HD)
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


# ---- v0.9 Brazilian items: the estilingue (slingshot, item visual "slingshot") ----
def wpn_slingshot():
    s = Spr(15, 13)
    s.bar(1, 6, 6.5, 1.1, WOOD)                 # handle, in the hand
    for x in (2, 4):                            # cord wraps
        s.bar(x, x, 6.5, 1.3, WOOD_DARK)
    for k in range(5):                          # the fork's two prongs
        x = 7 + k
        s.px(x, 5 - k, WOOD[3]); s.px(x, 6 - k, WOOD[2])
        s.px(x, 7 + k, WOOD[2]); s.px(x, 8 + k, WOOD[1])
    band = [(150, 82, 58), (120, 62, 44)]
    for k in range(8):                          # rubber bands pulled back to the pouch
        s.px(10 - k, 1 + k // 2, band[0]); s.px(10 - k, 11 - k // 2, band[1])
    s.px(1, 5, (96, 70, 48)); s.px(1, 6, (78, 56, 40)); s.px(1, 7, (78, 56, 40))   # pouch with a stone
    s.px(0, 6, STEEL[2])
    s.grime(31, 0.12)
    return s.finish(), (4, 6)


WEAPONS["slingshot"] = wpn_slingshot
# ---- end v0.9 Brazilian items ----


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
    ap.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 1)))
    ap.add_argument("--only", default="", help="comma-separated layers (e.g. shell_jacket,vest_light); "
                    "merges into the existing characters.json")
    args = ap.parse_args()
    os.makedirs(CHAR_DIR, exist_ok=True)
    global ONLY
    ONLY = [o for o in args.only.split(",") if o]

    cells, hand = build_sheets(args.verbose, args.workers)
    layers = {}
    for kind, anims in (("stand", STAND_ANIMS), ("ground", GROUND_ANIMS)):
        n = sum(c for _, c, _ in anims) * N_DIRS
        for name in sorted(cells[kind].keys()):
            per = cells[kind][name]
            atlas, frames = pack_crops([per.get(i) for i in range(n)])
            if atlas is None:
                continue
            key = f"{name}_{kind}"
            Image.fromarray(atlas, "RGBA").save(os.path.join(CHAR_DIR, key + ".png"), optimize=True)
            layers[key] = {"size": [atlas.shape[1] // HD, atlas.shape[0] // HD], "frames": frames}
            if args.verbose:
                print(f"  packed {key:28s} {atlas.shape[1]}x{atlas.shape[0]}", flush=True)

    meta = {
        "stand": {"frame": list(STAND_FRAME), "anchor": list(STAND_ANCHOR), "anims": anim_table(STAND_ANIMS),
                  "cols": sum(c for _, c, _ in STAND_ANIMS)},
        "ground": {"frame": list(GROUND_FRAME), "anchor": list(GROUND_ANCHOR), "anims": anim_table(GROUND_ANIMS),
                   "cols": sum(c for _, c, _ in GROUND_ANIMS)},
        "hand": hand["m"],
        "hand_f": hand["f"],
        "overlays": {name: spec["kind"] for name, spec in OV.SPECS.items()},
        "shells": {name: spec["region"] for name, spec in SH.SHELLS.items()},
        "layers": layers,
    }
    if ONLY:
        with open(os.path.join(CHAR_DIR, "characters.json")) as fh:
            old = json.load(fh)
        old["layers"].update(layers)
        # register overlays / shells added since the last full run
        old.setdefault("overlays", {}).update(meta["overlays"])
        old.setdefault("shells", {}).update(meta["shells"])
        meta = old
    with open(os.path.join(CHAR_DIR, "characters.json"), "w") as fh:
        json.dump(meta, fh, separators=(",", ":"))
    if not ONLY:
        build_weapons()


if __name__ == "__main__":
    main()
