"""Prop voxel models added in v0.4 (asset contract section 2.4).

Gathering from nature: the stump a felled tree leaves behind and the large
boulder that gives stone to a pickaxe. Registered after the v0.3 props so the
per-prop noise seeds of every existing model stay unchanged. Same conventions
as env_props: r0 front faces world +y, footprint x in [0, 16*fx), y in
[0, 16*fy), z up from the floor.
"""
import numpy as np

from env_kit import fbm3
from env_props import prop

BARK = (70, 56, 44)
HEART = (170, 140, 100)
RING = (128, 100, 70)


@prop("tree_stump", rot=1, h=12, pad=3)
def tree_stump(m, r):
    # Short trunk with flared roots and a fresh, pale cut face with growth rings.
    m.cyl(8, 8, 3.4, -1, 6, BARK, n=0.08)
    for dx, dy in ((3, 0), (-3, 1), (0, 3), (1, -3), (-2, -2)):
        m.seg((8, 8, 2.5), (8 + dx * 1.5, 8 + dy * 1.5, 0), 1.5, BARK, r1=0.7, n=0.08)
    rad = np.sqrt((m.X - 8) ** 2 + (m.Y - 8) ** 2)
    top = (rad <= 2.8) & (m.Z > 4.9) & (m.Z < 6)
    m.put(top, HEART, n=0.05, paint=True)
    m.put(top & (np.abs(rad - 1.5) < 0.42), RING, n=0.03, paint=True)
    m.put(top & (rad < 0.55), RING, n=0.03, paint=True)
    m.stain((60, 72, 48), 0.5, 0.3, 0.6, 0.78, seed=4, zmax=4)


@prop("boulder", rot=1, foot=(2, 2), h=28, pad=2)
def boulder(m, r):
    # Two fused lumps of weathered granite with moss low down and pale fracture faces.
    n = fbm3(m.X, m.Y, m.Z, 0.12, 3, 91)
    d1 = ((m.X - 15) / 13) ** 2 + ((m.Y - 17) / 12) ** 2 + ((m.Z + 2) / 18) ** 2
    d2 = ((m.X - 22) / 8) ** 2 + ((m.Y - 9) / 7) ** 2 + ((m.Z + 1) / 12) ** 2
    body = (np.minimum(d1, d2) + (n - 0.5) * 0.55) < 1.0
    m.put(body, (118, 116, 110), n=0.1)
    m.stain((92, 90, 86), 0.55, 0.18, 0.5, 0.72, seed=5)
    m.stain((150, 148, 140), 0.45, 0.25, 0.62, 0.8, seed=6)
    m.stain((78, 96, 54), 0.75, 0.3, 0.55, 0.72, seed=7, zmax=7)
    fleck = (m.m > 0) & (m.rng.random(m.shape) > 0.93)
    m.put(fleck, (160, 156, 148), n=0.04, paint=True)
