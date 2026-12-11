"""Chest / thigh print images for the wardrobe (v0.7.2).

Each print is a 128x128 RGBA image laid over a garment's print box
(see gen_characters.print_coords):
  torso box: x 0 = the wearer's right side, 1 = left side (so, seen from the
             front, the image reads left to right); y 0 = shoulder line,
             1 = waist.
  legs box:  x 0..0.5 = right thigh, 0.5..1 = left thigh; y 0 = hip, 1 = knee.

The prints copy the user's reference sheets (production art in
design/art/reference, not shipped): placement, size and colour follow each
figure there. Prints that were readable in the reference (the skull tee, the
university "U") were cut out of it by hand and live as PNGs next to these;
this script draws the rest. Real brand marks are NOT reproduced: each is an
original mark in the same place, size, colour and spirit, with a slightly
changed name (the user's instruction).

Run: python3 tools/asset-pipeline/gen_prints.py  (writes assets/sprites/prints/)
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "sprites", "prints")
S = 128            # output size
K = 4              # supersampling
FONT = "/usr/share/fonts/truetype/"
SANS_B = FONT + "dejavu/DejaVuSans-Bold.ttf"
SERIF_B = FONT + "liberation/LiberationSerif-Bold.ttf"
OBL_B = FONT + "freefont/FreeSansBoldOblique.ttf"
ITAL_B = FONT + "freefont/FreeSerifBoldItalic.ttf"

WHITE = (236, 234, 228)
CREAM = (232, 222, 190)
BLACK = (24, 24, 26)
GREY = (196, 196, 192)
YELLOW = (232, 200, 64)
RED = (200, 40, 44)
LIME = (150, 196, 120)

PRINTS = {}


def prt(name):
    def deco(fn):
        PRINTS[name] = fn
        return fn
    return deco


def canvas():
    im = Image.new("RGBA", (S * K, S * K), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def P(x, y):
    """Print-space (0..128) to the supersampled canvas."""
    return (x * K, y * K)


def font(path, px):
    return ImageFont.truetype(path, int(px * K))


def text_c(d, cx, y, s, path, px, fill, track=0.0, width=None):
    """Draw s centred on cx; if width is given the font is sized to fit it."""
    if width is not None:
        px = 4
        while d.textlength(s, font=font(path, px + 0.5)) + track * K * (len(s) - 1) <= width * K:
            px += 0.5
    f = font(path, px)
    w = d.textlength(s, font=f) + track * K * (len(s) - 1)
    x = cx * K - w / 2
    for ch in s:
        d.text((x, y * K), ch, font=f, fill=fill)
        x += d.textlength(ch, font=f) + track * K
    return px


def finish(im):
    return im.resize((S, S), Image.LANCZOS)


# ------------------------------------------------------------------ marks
def tick(d, cx, cy, w, fill):
    """The 'Niko' mark: a check made of a short and a long blade with a
    gap between them (an original mark in the spirit of a sports tick)."""
    h = w * 0.36
    x0, y0 = cx - w / 2, cy - h / 2
    # short blade: down-right
    d.polygon([P(x0, y0 + h * 0.30), P(x0 + w * 0.22, y0 + h * 0.98), P(x0 + w * 0.30, y0 + h * 0.80),
               P(x0 + w * 0.10, y0 + h * 0.22)], fill=fill)
    # long blade: from the bottom up to the right, tapering
    pts = []
    for i in range(13):
        t = i / 12
        x = x0 + w * (0.34 + 0.66 * t)
        y = y0 + h * (0.95 - 0.95 * t ** 0.85)
        pts.append((x, y))
    top = [P(x, y - (h * 0.30) * (1 - t)) for (x, y), t in zip(pts, [i / 12 for i in range(13)])]
    bot = [P(x, y) for x, y in pts]
    d.polygon(bot + top[::-1], fill=fill)


def oval_island(d, cx, cy, w, ring, inner, isle):
    """The 'Cortez' badge: a ring oval with an island and lighthouse."""
    h = w * 0.42
    d.ellipse([P(cx - w / 2, cy - h / 2), P(cx + w / 2, cy + h / 2)], fill=ring)
    t = w * 0.07
    d.ellipse([P(cx - w / 2 + t, cy - h / 2 + t), P(cx + w / 2 - t, cy + h / 2 - t)], fill=inner)
    # island: a low rounded hill with a lighthouse on its left shoulder
    base = cy + h * 0.16
    pts = [P(cx - w * 0.34, base)]
    for i in range(11):
        a = i / 10
        pts.append(P(cx - w * 0.34 + w * 0.68 * a, base - h * 0.28 * math.sin(math.pi * a) ** 0.7))
    pts.append(P(cx + w * 0.34, base))
    d.polygon(pts, fill=isle)
    lx = cx - w * 0.12
    d.rectangle([P(lx - w * 0.025, base - h * 0.62), P(lx + w * 0.025, base - h * 0.2)], fill=isle)
    d.polygon([P(lx - w * 0.04, base - h * 0.62), P(lx + w * 0.04, base - h * 0.62), P(lx, base - h * 0.74)], fill=isle)


def script2(d, cx, y, l1, l2, w, fill, outline=None, seed=3):
    """Two lines of hand-lettered brush script (the 'Sina World' look): a
    slanted bold face, each letter jittered in size and height."""
    rnd = random.Random(seed)
    for row, s in enumerate((l1, l2)):
        px = 4
        while d.textlength(s, font=font(OBL_B, px + 0.5)) <= w * K * 0.92:
            px += 0.5
        f = font(OBL_B, px)
        tw = d.textlength(s, font=f)
        x = cx * K - tw / 2 + (row * 0.06 - 0.03) * w * K
        yy = (y + row * px * 0.92) * K
        for ch in s:
            jy = rnd.uniform(-0.12, 0.12) * px * K
            fj = font(OBL_B, px * rnd.uniform(0.92, 1.12))
            if outline is not None:
                for ox, oy in ((-2, 0), (2, 0), (0, -2), (0, 2), (-2, -2), (2, 2)):
                    d.text((x + ox * K * 0.5, yy + jy + oy * K * 0.5), ch, font=fj, fill=outline)
            d.text((x, yy + jy), ch, font=fj, fill=fill)
            x += d.textlength(ch, font=f) * 0.94


def jumper(d, cx, cy, h, fill):
    """The 'Jordão' mark: a player in mid-air seen side-on, one knee drawn
    up, the other leg trailing, both hands lifting the ball overhead (an
    original pose)."""
    u = h / 10.0
    lw = max(1, int(u * 0.8 * K))
    head = (cx + u * 0.2, cy - u * 3.3)
    d.ellipse([P(head[0] - u * 0.85, head[1] - u * 0.85), P(head[0] + u * 0.85, head[1] + u * 0.85)], fill=fill)
    ball = (cx + u * 2.8, cy - u * 6.6)
    d.ellipse([P(ball[0] - u * 1.0, ball[1] - u * 1.0), P(ball[0] + u * 1.0, ball[1] + u * 1.0)], fill=fill)
    d.polygon([P(cx - u * 0.7, cy - u * 2.2), P(cx + u * 0.9, cy - u * 2.2), P(cx + u * 0.3, cy + u * 1.1),
               P(cx - u * 0.6, cy + u * 1.0)], fill=fill)
    d.line([P(cx + u * 0.7, cy - u * 2.0), P(cx + u * 2.6, cy - u * 3.2), P(ball[0] - u * 0.1, ball[1] + u * 1.0)],
           fill=fill, width=lw, joint="curve")
    d.line([P(cx - u * 0.4, cy - u * 2.0), P(cx + u * 0.4, cy - u * 4.6), P(ball[0] - u * 1.0, ball[1] + u * 0.3)],
           fill=fill, width=lw, joint="curve")
    d.line([P(cx, cy + u * 0.9), P(cx + u * 2.2, cy + u * 1.8), P(cx + u * 1.8, cy + u * 3.9)],
           fill=fill, width=int(lw * 1.2), joint="curve")
    d.line([P(cx - u * 0.4, cy + u * 0.9), P(cx - u * 1.6, cy + u * 2.9), P(cx - u * 3.4, cy + u * 4.0)],
           fill=fill, width=int(lw * 1.2), joint="curve")


def lizard(d, cx, cy, w, fill, outline_only=False):
    """The 'Lacosta' mark: a gecko seen from the side, tail curled up."""
    u = w / 10.0
    lw = int(u * 0.55 * K)
    body = [P(cx - u * 3.2, cy), P(cx - u * 1.5, cy - u * 0.9), P(cx + u * 1.8, cy - u * 0.8),
            P(cx + u * 3.6, cy - u * 0.2), P(cx + u * 4.6, cy + u * 0.15), P(cx + u * 3.4, cy + u * 0.55),
            P(cx + u * 1.6, cy + u * 0.7), P(cx - u * 1.5, cy + u * 0.8)]
    tail = [P(cx - u * 3.2, cy), P(cx - u * 4.4, cy - u * 0.6), P(cx - u * 4.9, cy - u * 1.6),
            P(cx - u * 4.4, cy - u * 2.2), P(cx - u * 3.9, cy - u * 1.8)]
    if outline_only:
        d.line(body + [body[0]], fill=fill, width=lw, joint="curve")
        d.line(tail, fill=fill, width=lw, joint="curve")
    else:
        d.polygon(body, fill=fill)
        d.line(tail, fill=fill, width=lw, joint="curve")
    for lx, s in ((-0.9, 1), (2.0, 1), (-0.4, -1), (2.5, -1)):
        d.line([P(cx + u * lx, cy + u * 0.6 * s), P(cx + u * (lx - 0.6), cy + u * 1.5 * s)], fill=fill, width=lw)
    d.ellipse([P(cx + u * 3.6, cy - u * 0.35), P(cx + u * 4.0, cy + u * 0.05)], fill=(0, 0, 0, 0) if not outline_only else fill)


def leaves(d, cx, cy, w, fill):
    """The 'Adibas' mark: three rounded leaves fanned from a small ring."""
    u = w / 10.0
    for ang in (-50, 0, 50):
        a = math.radians(ang - 90)
        ex, ey = cx + math.cos(a) * u * 2.6, cy + math.sin(a) * u * 2.6
        leaf = Image.new("RGBA", (int(u * 3.2 * K), int(u * 6.2 * K)), (0, 0, 0, 0))
        ImageDraw.Draw(leaf).ellipse([0, 0, leaf.width - 1, leaf.height - 1], fill=fill)
        leaf = leaf.rotate(-ang, expand=True, resample=Image.BICUBIC)
        d._image.alpha_composite(leaf, (int(ex * K - leaf.width / 2), int(ey * K - leaf.height / 2)))
    d.ellipse([P(cx - u * 1.0, cy - u * 0.4), P(cx + u * 1.0, cy + u * 1.4)], fill=fill)


def ring(d, cx, cy, w, fill):
    """The 'Oakly' mark: a flat ring crossed by a short bar."""
    h = w * 0.45
    t = w * 0.09
    d.ellipse([P(cx - w / 2, cy - h / 2), P(cx + w / 2, cy + h / 2)], fill=fill)
    d.ellipse([P(cx - w / 2 + t, cy - h / 2 + t * 0.7), P(cx + w / 2 - t, cy + h / 2 - t * 0.7)], fill=(0, 0, 0, 0))
    d.rectangle([P(cx - w * 0.18, cy - t * 0.35), P(cx + w * 0.18, cy + t * 0.35)], fill=fill)


def peak(d, cx, cy, w, fill):
    """The 'North Peak' mark: three parallel ridge lines under a summit."""
    u = w / 10.0
    lw = int(u * 0.9 * K)
    for i in range(3):
        o = i * u * 1.7
        d.line([P(cx - u * 4 + o * 0.3, cy + u * 3 - o * 0.2), P(cx - u * 0.5 + o * 0.4, cy - u * 2.5 + o),
                P(cx + u * 4, cy + u * 3 - o * 0.2)], fill=fill, width=lw, joint="curve")


# ------------------------------------------------------------------ prints
@prt("niko_tech")          # Tech set hoodies: small name over a big tick
def _p(col=WHITE):
    im, d = canvas()
    text_c(d, 64, 26, "NIKO", SANS_B, 7, col, track=1.0)
    tick(d, 64, 48, 62, col)
    return finish(im)


@prt("niko_tech_dark")
def _p2():
    return PRINTS["niko_tech"](BLACK)


@prt("niko_tick")          # dry-fit tee: one big tick on the chest
def _p3():
    im, d = canvas()
    tick(d, 64, 40, 56, WHITE)
    return finish(im)


@prt("niko_tick_small")    # tank top / windrunner: small tick on the left chest
def _p4():
    im, d = canvas()
    tick(d, 86, 30, 20, WHITE)
    return finish(im)


@prt("sina_world")         # script hoodie / tee: white brush lettering
def _p5(fill=WHITE, outline=None):
    im, d = canvas()
    script2(d, 64, 22, "Sina", "World", 84, fill, outline)
    return finish(im)


@prt("sina_world_gold")    # grey set: black lettering edged in gold
def _p6():
    return PRINTS["sina_world"](BLACK, YELLOW)


@prt("sina_world_cream")   # black set: cream lettering edged in gold
def _p7():
    return PRINTS["sina_world"](CREAM, (180, 150, 50))


@prt("trapstr")            # puffer: serif name across the chest
def _p8():
    im, d = canvas()
    text_c(d, 64, 24, "TRAPSTR", SERIF_B, 0, GREY, track=0.8, width=96)
    return finish(im)


@prt("cortez_oval")        # hoodie / tee: yellow ring badge, centre chest
def _p9():
    im, d = canvas()
    oval_island(d, 64, 42, 78, YELLOW, BLACK, YELLOW)
    return finish(im)


@prt("cortez_oval_cream")
def _p10():
    im, d = canvas()
    oval_island(d, 64, 40, 74, CREAM, BLACK, CREAM)
    return finish(im)


@prt("cortez_text")        # shell jacket: small text across the chest
def _p11():
    im, d = canvas()
    text_c(d, 64, 26, "CORTEZ", SERIF_B, 0, CREAM, track=1.0, width=70)
    return finish(im)


@prt("north_peak")         # puffer / jacket: small mark and name on the left chest
def _p12():
    im, d = canvas()
    peak(d, 88, 30, 16, WHITE)
    text_c(d, 88, 40, "NORTH PEAK", SANS_B, 0, WHITE, width=26)
    text_c(d, 38, 32, "NP", SANS_B, 0, WHITE, width=10)
    return finish(im)


@prt("essencials")         # beige hoodie: small black word high on the chest
def _p13():
    im, d = canvas()
    text_c(d, 64, 30, "ESSENCIALS", SANS_B, 0, BLACK, track=0.6, width=60)
    return finish(im)


@prt("jordao")             # red player mark, centre chest
def _p14(col=RED):
    im, d = canvas()
    jumper(d, 60, 52, 38, col)
    return finish(im)


@prt("lacosta_big")        # green hoodie: big outlined gecko
def _p15():
    im, d = canvas()
    lizard(d, 64, 40, 56, LIME, outline_only=True)
    return finish(im)


@prt("lacosta_small")      # polo: small gecko on the left chest
def _p16():
    im, d = canvas()
    lizard(d, 88, 30, 18, (70, 150, 80))
    return finish(im)


@prt("adibas")             # trefoil-style tee: leaves with the name under them
def _p17():
    im, d = canvas()
    leaves(d, 64, 40, 34, WHITE)
    text_c(d, 64, 54, "ADIBAS", SANS_B, 0, WHITE, track=0.8, width=40)
    return finish(im)


@prt("adibas_small")       # track hoodie: small leaves on the left chest
def _p18():
    im, d = canvas()
    leaves(d, 88, 30, 14, WHITE)
    return finish(im)


@prt("oakly")              # navy tee: white ring centre chest
def _p19():
    im, d = canvas()
    ring(d, 64, 38, 54, WHITE)
    return finish(im)


@prt("montcler")           # white puffer: small round badge on the left chest
def _p20():
    im, d = canvas()
    d.ellipse([P(82, 24), P(94, 36)], fill=(40, 60, 140))
    d.ellipse([P(84, 26), P(92, 34)], fill=WHITE)
    d.polygon([P(85, 33), P(88, 27), P(91, 33)], fill=(40, 60, 140))
    return finish(im)


@prt("arctex")             # black shell: small arch mark on the left chest
def _p21():
    im, d = canvas()
    d.arc([P(80, 24), P(98, 42)], 200, 340, fill=WHITE, width=int(2.2 * K))
    d.line([P(83, 36), P(89, 27), P(95, 36)], fill=WHITE, width=int(1.6 * K))
    return finish(im)


@prt("niko_leg")           # shorts / pants: small tick on the left thigh, low
def _p22():
    im, d = canvas()
    tick(d, 96, 92, 20, WHITE)
    return finish(im)


@prt("sina_leg")           # purple shorts: script down the left leg
def _p23():
    im, d = canvas()
    script2(d, 92, 24, "Sina", "World", 56, WHITE, None, seed=7)
    return finish(im)


@prt("jordao_leg")         # black shorts: small red player mark on the left thigh, low
def _p24b():
    im, d = canvas()
    jumper(d, 96, 90, 24, RED)
    return finish(im)


@prt("cortez_leg")         # cargo: small yellow oval on the left thigh
def _p24():
    im, d = canvas()
    oval_island(d, 96, 40, 26, YELLOW, BLACK, YELLOW)
    return finish(im)


@prt("police_vest")        # ballistic vest: POLICE across the chest plate
def _p25():
    im, d = canvas()
    text_c(d, 64, 34, "POLICE", SANS_B, 0, (206, 207, 208), width=72)
    return finish(im)


@prt("red_cross")          # medic tee / scrubs: small red cross on the left chest
def _p26():
    im, d = canvas()
    d.rectangle([P(84, 24), P(92, 40)], fill=RED)
    d.rectangle([P(80, 28), P(96, 36)], fill=RED)
    return finish(im)


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, fn in PRINTS.items():
        fn().save(os.path.join(OUT, name + ".png"))
    print(len(PRINTS), "prints ->", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
