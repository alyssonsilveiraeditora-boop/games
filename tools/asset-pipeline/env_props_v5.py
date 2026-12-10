"""Prop voxel models added in v0.5 (asset contract section 2.4).

Stairs between the floors of a building: a flight going up to the floor
above and an opening in the floor with steps going down. Both are 1 x 2
tiles, entered from the front (world +y), and registered after the v0.4
props so the per-prop noise seeds of every existing model stay unchanged.
Same conventions as env_props: r0 front faces world +y, footprint x in
[0, 16), y in [0, 32), z up from the floor (40 voxels = one storey).
"""
from env_props import prop, wear

WOOD = (120, 88, 58)
TREAD = (142, 108, 72)
STRINGER = (84, 62, 44)
RAIL = (64, 54, 46)
HOLE = (22, 20, 18)


@prop("stairs_up", rot=1, foot=(1, 2), h=44, pad=1)
def stairs_up(m, r):
    # Eight steps rising from the front (y = 32) to the back (y = 0), each
    # 4 voxels deep and 5 high, between two side stringers, with a handrail.
    steps = 8
    for i in range(steps):
        y1 = 32 - i * 4
        z1 = (i + 1) * 5
        m.box(2, y1 - 4, 0, 14, y1, z1, WOOD, n=0.06, grain=0)
        m.box(2, y1 - 4, z1 - 1, 14, y1, z1, TREAD, n=0.05, grain=0, paint=True)
        m.box(2, y1 - 1, z1 - 5, 14, y1, z1 - 1, (104, 76, 50), n=0.05, paint=True)
    for sx in (1, 14):
        for i in range(steps):
            y1 = 32 - i * 4
            m.box(sx, y1 - 4, 0, sx + 1, y1, (i + 1) * 5 + 2, STRINGER, n=0.05)
    # Handrail on the right side: posts and a sloping rail.
    for i in range(0, steps, 2):
        y = 31 - i * 4
        z = (i + 1) * 5 + 2
        m.box(14, y - 1, z, 15, y, z + 12, RAIL, n=0.04)
    m.seg((14.5, 30.5, 19), (14.5, 2.5, 52), 0.7, RAIL, n=0.04)
    wear(m, 0.18, 6)


@prop("stairs_down", rot=1, foot=(1, 2), h=22, pad=1)
def stairs_down(m, r):
    # An opening in the floor: steps fading into the dark below, a low
    # railing on the back and sides, open at the front.
    for i in range(8):
        y0 = 30 - i * 4 if i else 28
        y1 = y0 + 4 if i else 32
        f = max(0.12, 1.0 - i * 0.13)
        col = tuple(int(c * f) for c in TREAD)
        m.box(2, max(1, y0), 0, 14, min(31, y1), 1, col, n=0.05, grain=0)
        m.box(2, max(1, y0), 0, 14, max(1, y0) + 1, 1, tuple(int(c * f * 0.7) for c in TREAD), n=0.03, paint=True)
    m.box(2, 1, 0, 14, 5, 1, HOLE, n=0.02, paint=True)
    # Frame around the opening, flush with the floor.
    m.box(0, 0, 0, 16, 1, 2, STRINGER, n=0.05)
    for sx in (0, 15):
        m.box(sx, 0, 0, sx + 1, 32, 2, STRINGER, n=0.05)
    # Railing: back and both sides (posts + top rail), open at the front.
    for sx in (0, 15):
        for y in (1, 10, 19, 27):
            m.box(sx, y, 2, sx + 1, y + 1, 18, RAIL, n=0.04)
        m.box(sx, 0, 17, sx + 1, 28, 19, RAIL, n=0.04)
    for x in (4, 8, 12):
        m.box(x, 0, 2, x + 1, 1, 18, RAIL, n=0.04)
    m.box(0, 0, 17, 16, 1, 19, RAIL, n=0.04)
    wear(m, 0.16, 4)
