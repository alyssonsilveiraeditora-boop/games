"""Prop voxel models of the v0.9 Brazilian items (asset contract section 2.4).

hammock_placed: the hammock ("rede de dormir", item rede_dormir) the player
sets up: a striped cotton hammock with a fringe, hung on a portable wooden
stand. 1x2 tiles, two rotations (BrItems.HAMMOCK_PROP, a bed for
Respawn.BEDS). Registered after the v0.7.3 props so the per-prop noise seeds
of every existing model stay unchanged. Same conventions as env_props: r0
front faces world +y, footprint x in [0, 16), y in [0, 32), z up.
"""
from env_props import prop, wear

WOOD = (104, 76, 50)
WOOD_L = (132, 98, 64)
ROPE = (150, 136, 96)
# The item icon's colours (items_br.json rede_dormir): red, blue, cream.
STRIPES = [(140, 74, 66), (201, 180, 138), (79, 106, 138), (201, 180, 138)]


@prop("hammock_placed", rot=2, foot=(1, 2), h=30)
def hammock_placed(m, r):
    """A striped hammock sagging between the two A-frames of a wooden stand,
    a fringe along both edges and a folded sheet in the hollow."""
    m.box(7, 1, 0, 9, 31, 2, WOOD, n=0.05)                               # base beam
    for y in (1.5, 30.5):
        m.box(3, y - 1.2, 0, 13, y + 1.2, 1.5, WOOD, n=0.05)              # feet
        m.seg((5, y, 1), (8, y, 24), 0.9, WOOD_L, n=0.05)                 # A-frame
        m.seg((11, y, 1), (8, y, 24), 0.9, WOOD_L, n=0.05)
    for (y0, y1) in ((2.5, 6.5), (29.5, 25.5)):
        for x in (6, 8, 10):
            m.seg((8, y0, 22.5), (x, y1, 15), 0.35, ROPE, n=0.02)         # end cords
    for y in range(6, 26):
        t = (y + 0.5 - 16) / 10.0
        z0 = 6.0 + 9.0 * t * t                                             # sag along the length
        for x in range(4, 12):
            dz = ((x + 0.5 - 8) / 4.0) ** 2 * 4.0                         # the cloth curls up at the sides
            col = STRIPES[((x - 4) // 2) % len(STRIPES)]
            m.box(x, y, z0 + dz - 0.5, x + 1, y + 1, z0 + dz + 1, col, n=0.06)
        for x in (3.5, 12):                                                # fringe ("varanda")
            m.box(x, y, z0 + 2.0, x + 0.5, y + 0.5, z0 + 4.5, STRIPES[1], n=0.04)
    m.box(6, 13, 7, 10, 19, 8, (96, 104, 86), n=0.07)                      # a folded sheet in it
    wear(m, 0.14, 4)

