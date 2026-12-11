"""Prop voxel models added in v0.7.3 (asset contract section 2.4).

Clothing store furniture: a rack of hanging clothes, a low shelf of shoes
and a counter of accessories. Registered after the v0.5 props so the
per-prop noise seeds of every existing model stay unchanged. Same
conventions as env_props: r0 front faces world +y, footprint x in [0, 16),
y in [0, 16), z up from the floor.
"""
import numpy as np

from env_props import prop, wear

CHROME = (168, 172, 172)
CHROME_D = (112, 116, 118)
WOOD = (96, 68, 46)
WOOD_L = (128, 94, 62)
# Garment colours after the player's sketches: black, white, red, navy,
# olive, beige, grey, green, denim, orange.
CLOTH = [(34, 34, 38), (214, 210, 200), (150, 40, 40), (40, 52, 84), (86, 92, 58), (178, 160, 122),
         (110, 112, 116), (52, 96, 60), (70, 92, 124), (196, 106, 48), (120, 60, 90), (60, 60, 64)]
SOLE = (222, 218, 206)


def _cloth(rng):
    return CLOTH[int(rng.integers(len(CLOTH)))]


@prop("clothes_rack", h=36)
def clothes_rack(m, r):
    """A chrome rail on two T-feet with shirts, hoodies and coats hanging
    from it, seen edge-on along the rail; one has fallen to the floor."""
    rng = np.random.default_rng(301 + r)
    for x in (1, 14):
        m.box(x, 3, 0, x + 1, 13, 1, CHROME_D, n=0.02)                  # foot
        m.box(x, 7.5, 1, x + 1, 8.5, 30, CHROME, n=0.02)                 # post
    m.box(1, 7.5, 29, 15, 8.5, 30, CHROME, n=0.02)                       # rail
    x = 2.0
    while x < 14:
        col = _cloth(rng)
        long = rng.random() < 0.3
        z0 = 6 if long else int(rng.integers(12, 16))
        m.box(x, 7.7, 27, x + 1, 8.3, 29, CHROME_D, n=0)                # hanger hook
        m.box(x, 4, 26, x + 1, 12, 27, CHROME_D, n=0)                   # hanger bar
        m.box(x, 4, z0, x + 1, 12, 26, col, n=0.05)                     # body
        m.box(x, 3, 18 if not long else 10, x + 1, 4, 25, col, n=0.06)  # sleeve, front
        m.box(x, 12, 18 if not long else 10, x + 1, 13, 25, col, n=0.06)
        if rng.random() < 0.4:                                          # a print or a stripe
            pc = CLOTH[(CLOTH.index(col) + 1 + int(rng.integers(3))) % len(CLOTH)]
            m.box(x, 6, z0 + 5, x + 1, 10, z0 + 8, pc, n=0.04, paint=True)
        x += 1.6
    m.box(3, 11, 0, 11, 15, 1, _cloth(rng), n=0.07)                     # fallen shirt
    m.box(5, 10, 1, 9, 13, 2, _cloth(rng), n=0.07)
    wear(m, 0.18, 6)


@prop("shoe_shelf", h=30)
def shoe_shelf(m, r):
    """A wooden wall shelf with four tiers of sneakers and boots, a few
    pairs missing and one knocked to the floor."""
    rng = np.random.default_rng(331 + r)
    m.box(0, 3, 0, 16, 4, 27, WOOD, n=0.04, grain=2)                     # back
    for x in (0, 15):
        m.box(x, 3, 0, x + 1, 13, 27, WOOD_L, n=0.04, grain=2)           # sides
    for z in (0, 7, 14, 21):
        m.box(0, 4, z, 16, 13, z + 1, WOOD_L, n=0.04, grain=0)           # boards
        x = 1
        while x < 14:
            if rng.random() < 0.22:
                x += 3
                continue
            col = _cloth(rng)
            boot = rng.random() < 0.25
            for k in (0, 1.6):                                          # a pair, toes out
                m.box(x + k, 6, z + 1, x + k + 1.4, 12, z + 2, SOLE, n=0.02)
                m.box(x + k, 6, z + 2, x + k + 1.4, 12, z + 4, col, n=0.05)
                m.box(x + k, 6, z + 4, x + k + 1.4, 8, z + (7 if boot else 5), col, n=0.05)
                if not boot and rng.random() < 0.6:
                    m.box(x + k, 10, z + 2, x + k + 1.4, 11, z + 4, SOLE, n=0, paint=True)
            x += 4
    m.box(0, 3, 27, 16, 13, 28, WOOD, n=0.04)                            # top
    m.box(5, 13, 0, 7, 16, 2, _cloth(rng), n=0.05)                       # dropped shoe
    m.box(5, 13, 0, 7, 16, 0.6, SOLE, n=0.02)
    wear(m, 0.2, 7)


@prop("accessory_case", h=26)
def accessory_case(m, r):
    """A low glass-fronted counter with caps, sunglasses, scarves and
    chains laid out on top and a small mirror at the back."""
    rng = np.random.default_rng(361 + r)
    m.box(0, 2, 0, 16, 14, 11, WOOD, n=0.04, grain=0)
    m.box(1, 13, 2, 15, 14, 10, (52, 72, 78), n=0.03, paint=True)       # glass front
    m.box(2, 13.5, 3, 5, 14, 9, (130, 156, 160), n=0, paint=True)       # glint
    m.box(0, 2, 11, 16, 14, 12, WOOD_L, n=0.03)                          # top
    # Folded scarves.
    for i, x in enumerate((1.5, 5.5)):
        c = _cloth(rng)
        m.box(x, 9, 12, x + 3, 13, 13, c, n=0.05)
        m.box(x, 9, 13, x + 3, 13, 14, CLOTH[(CLOTH.index(c) + 2) % len(CLOTH)], n=0.05)
    # Caps: a dome and a brim.
    for x in (10.0, 13.0):
        c = _cloth(rng)
        m.box(x - 1.5, 9, 12, x + 1.5, 12, 14, c, n=0.05)
        m.box(x - 1, 12, 12, x + 1, 14, 12.6, c, n=0.05)
    # Sunglasses and a chain at the back.
    m.box(2, 5, 12, 4, 6, 13, (24, 24, 28), n=0)
    m.box(5, 5, 12, 7, 6, 13, (24, 24, 28), n=0)
    m.box(4, 5.3, 12.4, 5, 5.7, 12.8, (24, 24, 28), n=0)
    m.box(9, 4, 12, 14, 5, 12.5, (200, 180, 90), n=0.02)
    # Mirror on a stand.
    m.box(7, 2.5, 12, 9, 3.5, 23, WOOD, n=0.03)
    m.box(5, 3, 15, 11, 3.6, 24, (150, 176, 182), n=0.02)
    m.box(5.5, 3, 18, 7, 3.6, 22, (210, 226, 228), n=0, paint=True)
    wear(m, 0.16, 5)
