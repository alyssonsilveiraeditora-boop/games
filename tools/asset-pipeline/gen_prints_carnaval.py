"""Abadá prints for the Carnaval costumes (v0.9.0).

An abadá is the shirt a carnival "bloco" (street band) sells to the people
who parade with it, printed with the bloco's name. These blocos are
fictional (Santa Aurora, March 2004). Same 128x128 print box as gen_prints:
x 0 = the wearer's right, y 0 = shoulder line, 1 = waist.

Run: python3 tools/asset-pipeline/gen_prints_carnaval.py  (writes assets/sprites/prints/carnaval_*.png)
"""
import math
import os

from PIL import ImageDraw

import gen_prints as GP
from gen_prints import P, canvas, finish, text_c, SANS_B, OBL_B

NAVY = (28, 34, 78)
WHITE = (240, 238, 230)
RED = (206, 36, 40)
SUN = (246, 196, 40)
PINK = (232, 80, 150)
GREEN = (40, 150, 70)

PRINTS = {}


def prt(name):
    def deco(fn):
        PRINTS[name] = fn
        return fn
    return deco


def fit_px(s, path, width):
    """Font size (print px) at which [param s] fills [param width]."""
    from PIL import Image
    m = ImageDraw.Draw(Image.new("L", (8, 8)))
    px = 4
    while m.textlength(s, font=GP.font(path, px + 0.5)) <= width * GP.K:
        px += 0.5
    return px


def outlined(d, cx, y, s, path, fill, edge, width, thick=2.2):
    """Text with an outline (readable on any shirt colour)."""
    px = fit_px(s, path, width)
    for a in range(12):
        dx, dy = math.cos(a * math.pi / 6) * thick, math.sin(a * math.pi / 6) * thick
        text_c(d, cx + dx, y + dy, s, path, px, edge)
    text_c(d, cx, y, s, path, px, fill)
    return px


def confetti(d, seed, box, n, colors):
    import random
    rnd = random.Random(seed)
    x0, y0, x1, y1 = box
    for _ in range(n):
        x, y = rnd.uniform(x0, x1), rnd.uniform(y0, y1)
        r = rnd.uniform(1.6, 2.8)
        d.ellipse([P(x - r, y - r), P(x + r, y + r)], fill=rnd.choice(colors))


@prt("carnaval_aflitos")
def aflitos():
    """BLOCO DOS AFLITOS: the name in two lines over the chest, a star and
    confetti."""
    im, d = canvas()
    outlined(d, 64, 22, "BLOCO DOS", SANS_B, NAVY, WHITE, 70)
    outlined(d, 64, 38, "AFLITOS", OBL_B, RED, WHITE, 96, 2.8)
    # a five-pointed star under the name
    cx, cy, ro, ri = 64, 82, 13, 5.5
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        r = ro if i % 2 == 0 else ri
        pts.append(P(cx + r * math.cos(a), cy + r * math.sin(a)))
    d.polygon(pts, fill=WHITE)
    pts2 = [((x - cx * GP.K) * 0.72 + cx * GP.K, (y - cy * GP.K) * 0.72 + cy * GP.K) for x, y in pts]
    d.polygon(pts2, fill=SUN)
    confetti(d, 5, (28, 66, 100, 100), 14, [RED, NAVY, GREEN, PINK])
    text_c(d, 64, 102, "CARNAVAL 2004", SANS_B, fit_px("CARNAVAL 2004", SANS_B, 46), NAVY)
    return finish(im)


@prt("carnaval_aurora")
def aurora():
    """BLOCO SANTA AURORA: a rising sun with rays and the name."""
    im, d = canvas()
    cx, cy = 64, 64
    for i in range(9):                     # rays
        a = math.pi + i * math.pi / 8
        d.polygon([P(cx + 15 * math.cos(a - 0.08), cy + 15 * math.sin(a - 0.08)),
                   P(cx + 34 * math.cos(a), cy + 34 * math.sin(a)),
                   P(cx + 15 * math.cos(a + 0.08), cy + 15 * math.sin(a + 0.08))], fill=SUN)
    d.pieslice([P(cx - 17, cy - 17), P(cx + 17, cy + 17)], 180, 360, fill=WHITE)
    d.pieslice([P(cx - 14, cy - 14), P(cx + 14, cy + 14)], 180, 360, fill=SUN)
    d.rectangle([P(24, cy), P(104, cy + 2.5)], fill=NAVY)
    outlined(d, 64, 12, "BLOCO", SANS_B, NAVY, WHITE, 44)
    outlined(d, 64, 70, "SANTA AURORA", SANS_B, RED, WHITE, 100, 2.4)
    return finish(im)


def main():
    os.makedirs(GP.OUT, exist_ok=True)
    for name, fn in PRINTS.items():
        fn().save(os.path.join(GP.OUT, name + ".png"))
    print(len(PRINTS), "prints ->", os.path.normpath(GP.OUT))


if __name__ == "__main__":
    main()
