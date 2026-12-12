"""Stroke letterforms for text painted into the art (v0.9 Brazilian content).

Signs ("Metrô", "ESTAÇÃO", "BILHETERIA") and wall graffiti (pichação) are
rasterised at generation time from these hand-written polylines, so the
pipeline ships no font file and the output does not depend on the fonts of
the machine that runs it.

A glyph lives on a grid 4 units wide and 6 units tall: x to the right, y
DOWN from the cap line (y = 0) to the baseline (y = 6). Accents sit above
the cap line (negative y) and the cedilla below the baseline. Lower-case
letters have their x-height at y = 2.5.

`layout()` turns a string into segments, `field()` gives the distance (in
output samples) from each sample of a grid to the nearest stroke, and the
callers threshold it: thin for pixo tags, fat with an outline for bubble
letters, medium with spray noise for survivor messages.
"""
import numpy as np

_O = [(0.8, 0), (3.2, 0), (4, 0.8), (4, 5.2), (3.2, 6), (0.8, 6), (0, 5.2), (0, 0.8), (0.8, 0)]
_O_LOW = [(0.8, 2.5), (3.2, 2.5), (4, 3.3), (4, 5.2), (3.2, 6), (0.8, 6), (0, 5.2), (0, 3.3), (0.8, 2.5)]
_A = [[(0, 6), (0, 1.5), (1.2, 0), (2.8, 0), (4, 1.5), (4, 6)], [(0, 3.4), (4, 3.4)]]
_C = [[(4, 0.9), (3.2, 0), (0.8, 0), (0, 0.8), (0, 5.2), (0.8, 6), (3.2, 6), (4, 5.1)]]
TILDE = [[(0.5, -0.9), (1.3, -1.6), (2.7, -0.9), (3.5, -1.6)]]
ACUTE = [[(1.5, -0.7), (2.9, -1.8)]]
CIRC = [[(0.9, -0.8), (2.0, -1.8), (3.1, -0.8)]]
CIRC_LOW = [[(0.9, 1.7), (2.0, 0.7), (3.1, 1.7)]]
CEDILLA = [[(2.0, 6.0), (2.0, 6.9), (2.9, 7.3), (1.6, 8.0)]]

GLYPHS = {
    "A": _A,
    "B": [[(0, 0), (0, 6), (3.1, 6), (4, 5.1), (4, 3.9), (3.1, 3), (0, 3)],
          [(0, 0), (2.9, 0), (3.7, 0.8), (3.7, 2.2), (2.9, 3)]],
    "C": _C,
    "D": [[(0, 0), (0, 6), (2.5, 6), (4, 4.5), (4, 1.5), (2.5, 0), (0, 0)]],
    "E": [[(4, 0), (0, 0), (0, 6), (4, 6)], [(0, 3), (3, 3)]],
    "F": [[(4, 0), (0, 0), (0, 6)], [(0, 3), (3, 3)]],
    "G": [[(4, 0.9), (3.2, 0), (0.8, 0), (0, 0.8), (0, 5.2), (0.8, 6), (3.2, 6), (4, 5.2), (4, 3.4), (2.2, 3.4)]],
    "H": [[(0, 0), (0, 6)], [(4, 0), (4, 6)], [(0, 3), (4, 3)]],
    "I": [[(2, 0), (2, 6)], [(0.9, 0), (3.1, 0)], [(0.9, 6), (3.1, 6)]],
    "J": [[(4, 0), (4, 5.1), (3.1, 6), (0.9, 6), (0, 5.1)]],
    "K": [[(0, 0), (0, 6)], [(4, 0), (0, 3.6)], [(1.4, 2.4), (4, 6)]],
    "L": [[(0, 0), (0, 6), (4, 6)]],
    "M": [[(0, 6), (0, 0), (2, 3.2), (4, 0), (4, 6)]],
    "N": [[(0, 6), (0, 0), (4, 6), (4, 0)]],
    "O": [_O],
    "P": [[(0, 6), (0, 0), (3, 0), (4, 1), (4, 2.4), (3, 3.4), (0, 3.4)]],
    "Q": [_O, [(2.4, 4.4), (4.3, 6.5)]],
    "R": [[(0, 6), (0, 0), (3, 0), (4, 1), (4, 2.4), (3, 3.4), (0, 3.4)], [(1.8, 3.4), (4, 6)]],
    "S": [[(4, 0.9), (3.2, 0), (0.8, 0), (0, 0.8), (0, 2.2), (0.8, 3), (3.2, 3), (4, 3.8), (4, 5.2),
           (3.2, 6), (0.8, 6), (0, 5.1)]],
    "T": [[(0, 0), (4, 0)], [(2, 0), (2, 6)]],
    "U": [[(0, 0), (0, 5.2), (0.8, 6), (3.2, 6), (4, 5.2), (4, 0)]],
    "V": [[(0, 0), (2, 6), (4, 0)]],
    "W": [[(0, 0), (0.9, 6), (2, 2.4), (3.1, 6), (4, 0)]],
    "X": [[(0, 0), (4, 6)], [(4, 0), (0, 6)]],
    "Y": [[(0, 0), (2, 3), (4, 0)], [(2, 3), (2, 6)]],
    "Z": [[(0, 0), (4, 0), (0, 6), (4, 6)]],
    "Ã": _A + TILDE,
    "Á": _A + ACUTE,
    "Ç": _C + CEDILLA,
    "Ô": [_O] + CIRC,
    "0": [_O, [(3.6, 0.6), (0.4, 5.4)]],
    "1": [[(0.9, 1.2), (2.2, 0), (2.2, 6)], [(0.9, 6), (3.5, 6)]],
    "2": [[(0, 1), (0.9, 0), (3.1, 0), (4, 0.9), (4, 2.3), (0, 6), (4, 6)]],
    "3": [[(0, 0.7), (0.8, 0), (3.2, 0), (4, 0.8), (4, 2.2), (3.2, 3), (1.4, 3)],
          [(3.2, 3), (4, 3.8), (4, 5.2), (3.2, 6), (0.8, 6), (0, 5.3)]],
    "4": [[(3, 6), (3, 0), (0, 4.2), (4, 4.2)]],
    "5": [[(4, 0), (0, 0), (0, 2.8), (3.2, 2.8), (4, 3.6), (4, 5.2), (3.2, 6), (0.8, 6), (0, 5.2)]],
    "6": [[(3.8, 0.4), (3, 0), (0.8, 0), (0, 0.8), (0, 5.2), (0.8, 6), (3.2, 6), (4, 5.2), (4, 3.8),
           (3.2, 3), (0, 3)]],
    "7": [[(0, 0), (4, 0), (1.5, 6)]],
    "8": [[(0.8, 3), (0, 2.2), (0, 0.8), (0.8, 0), (3.2, 0), (4, 0.8), (4, 2.2), (3.2, 3), (0.8, 3),
           (0, 3.8), (0, 5.2), (0.8, 6), (3.2, 6), (4, 5.2), (4, 3.8), (3.2, 3)]],
    "9": [[(4, 3), (0.8, 3), (0, 2.2), (0, 0.8), (0.8, 0), (3.2, 0), (4, 0.8), (4, 5.2), (3.2, 6),
           (0.8, 6), (0.2, 5.6)]],
    "-": [[(0.8, 3.2), (3.2, 3.2)]],
    "/": [[(0.6, 6), (3.4, 0)]],
    ".": [[(1.8, 5.8), (2.2, 5.8)]],
    "!": [[(2, 0), (2, 4.1)], [(1.8, 5.8), (2.2, 5.8)]],
    "→": [[(0, 3), (4, 3)], [(2.4, 1.3), (4, 3), (2.4, 4.7)]],
    "e": [[(0.1, 4.3), (4, 4.3), (4, 3.3), (3.2, 2.5), (0.8, 2.5), (0, 3.3), (0, 5.2), (0.8, 6), (3.7, 6)]],
    "t": [[(1.6, 0.7), (1.6, 5.2), (2.4, 6), (3.6, 6)], [(0.2, 2.5), (3.4, 2.5)]],
    "r": [[(0.6, 2.5), (0.6, 6)], [(0.6, 3.7), (1.8, 2.5), (3.7, 2.5)]],
    "o": [_O_LOW],
    "ô": [_O_LOW] + CIRC_LOW,
}
WIDTH = {"I": 4.0, "1": 4.0, ".": 4.0, "!": 4.0, "t": 3.6, "r": 3.7, "-": 4.0, " ": 2.6}
GAP = 1.3


def layout(text, gap=GAP):
    """Segments [(x0, y0, x1, y1), ...] of `text` in glyph units, laid out
    left to right from x = 0, and the total advance width."""
    segs = []
    x = 0.0
    for i, ch in enumerate(text):
        if ch == " ":
            x += WIDTH[" "] + gap
            continue
        strokes = GLYPHS[ch]
        for st in strokes:
            for (a, b), (c, d) in zip(st[:-1], st[1:]):
                segs.append((x + a, b, x + c, d))
        x += WIDTH.get(ch, 4.0) + (gap if i < len(text) - 1 else 0.0)
    return segs, x


def transform(segs, sx, sy, ox, oy, slant=0.0, jitter=None):
    """Glyph units -> output samples: u = ox + sx * x + slant * (6 - y) * sy,
    v = oy + sy * y (v DOWN). `jitter(x, y)` -> (du, dv) bends the strokes."""
    out = []
    for x0, y0, x1, y1 in segs:
        p = []
        for x, y in ((x0, y0), (x1, y1)):
            u = ox + sx * x + slant * (6 - y) * sy
            v = oy + sy * y
            if jitter is not None:
                du, dv = jitter(x, y)
                u, v = u + du, v + dv
            p.append((u, v))
        out.append((p[0][0], p[0][1], p[1][0], p[1][1]))
    return out


def field(segs, U, V):
    """Distance from each sample (U, V arrays) to the nearest segment."""
    d = np.full(U.shape, 1e9)
    for x0, y0, x1, y1 in segs:
        dx, dy = x1 - x0, y1 - y0
        L2 = dx * dx + dy * dy
        if L2 < 1e-9:
            q = (U - x0) ** 2 + (V - y0) ** 2
        else:
            t = np.clip(((U - x0) * dx + (V - y0) * dy) / L2, 0.0, 1.0)
            q = (U - x0 - t * dx) ** 2 + (V - y0 - t * dy) ** 2
        d = np.minimum(d, q)
    return np.sqrt(d)


def fit(text, width, height, gap=GAP):
    """Uniform-ish scale (sx, sy) that fits `text` into width x height
    samples (letters keep their 4:6 shape unless the box forces a squeeze)."""
    _, w = layout(text, gap)
    sx = width / max(w, 1e-6)
    sy = height / 6.0
    return sx, sy
