"""icons_br.py -- v0.9 Brazilian item icons for gen_icons.py.

Draw functions for the icon shapes of assets/data/items_br.json (pao_frances,
coxinha, botijao, rojao...) and item-specific variants of shapes gen_icons.py
already has (feijoada in the bowl, the guarana can, the 600 ml beer bottle,
the lime...). Other items keep the original drawing of those shapes.

Same art rules as gen_icons.py: dark muted palette, no anti-aliasing, 1px dark
outline (added by Icon.render), light from the upper-left, 3-5 tones per
colour. Every pixel is procedural and deterministic.

gen_icons.py calls register(<gen_icons module>) once when it is loaded.
"""
import numpy as np

g = None  # the gen_icons module, set by register()
_SHAPES = {}
_VARIANTS = {}


def shape(*names):
    def deco(fn):
        for n in names:
            _SHAPES[n] = fn
        return fn
    return deco


def variant(name, ids):
    """Item-specific drawing for a shape that gen_icons.py already draws:
    fn(ic, it, orig) runs for the listed item ids, orig(ic, it) for the rest."""
    def deco(fn):
        _VARIANTS[name] = (frozenset(ids), fn)
        return fn
    return deco


def register(gi):
    """Adds the shapes to gi.SHAPES and wraps the shared shapes for our ids."""
    global g
    g = gi
    if getattr(gi, "_icons_br_registered", False):
        return
    gi._icons_br_registered = True
    gi.SHAPES.update(_SHAPES)
    for name, (ids, fn) in _VARIANTS.items():
        orig = gi.SHAPES[name]

        def wrapped(ic, it, _ids=ids, _fn=fn, _orig=orig):
            if it.id in _ids:
                return _fn(ic, it, _orig)
            return _orig(ic, it)
        gi.SHAPES[name] = wrapped


def _u(ic, F):
    return F.loc(ic.X, ic.Y)


# ============================================================ bakery & snacks
@shape("pao_frances")
def sh_pao_frances(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = g.Fr(16, 17, -16)
    m = ic.ell(0, 0, 13.5, 7.2, c0, fr=F, mat="organic", p=1.6, noise=0.08)
    U, V = _u(ic, F)
    # the "pestana": one long slash along the top opening on light crumb
    lens = ic.m_poly([(-9.5, -0.8), (-4, -3.4), (3, -4.0), (9.5, -2.2), (3, -1.6), (-4, -0.9)], F) & m
    ic.fill(lens, c1, "organic", n=ic.n_sph(0, -3.6, 10, 2.6, F), seam="none")
    ic.fill(lens & ~g.nb(lens, 0, -1), c0, tone=1, seam="none")   # crust lip above the cut
    ic.fill(g.nb(lens, 0, -1) & m & ~lens, c0, tone=3, seam="none")  # shadow under the lip
    # floury bottom crust, a little darker
    ic.fill(m & (V > 4.5), c0, tone=3, seam="none")
    ic.fill(m & (V > 4.5) & (ic.hashn(4) > 0.8), c1, tone=2, seam="none")


@shape("coxinha")
def sh_coxinha(ic, it):
    c0, c1 = it.c(0), it.c(1)
    body = ic.m_ell(16, 20.5, 9.5, 8.0) | ic.m_ell(16, 15, 6.6, 8.5) | \
        ic.m_poly([(15.4, 3.0), (17.2, 3.4), (21.5, 12), (10.5, 12)])
    body &= ic.Y < 28
    ic.fill(body, c0, "organic", n=ic.n_sph(16, 17, 10.5, 12.5, p=1.25), noise=0.22)
    h = ic.hashn(3)
    ic.fill(body & (h > 0.82), c0, tone=4, seam="none", keep=True)        # dark crumbs
    ic.fill(body & (h < 0.06), c1, tone=1, seam="none", keep=True)        # light crumbs
    ic.fill(body & (ic.Y > 26), c0, tone=3, seam="none")                   # flat base in shade
    # small bite on the right shows the chicken filling
    bite = ic.m_ell(26.2, 14.5, 3.4, 3.2)
    inside = ic.m_ell(24.6, 15.2, 2.6, 2.6) & body & ~bite
    ic.cut(bite)
    ic.fill(inside, c1, "organic", n=ic.n_sph(26, 16, 3.5, 3.5), seam="none")
    ic.fill(inside & (ic.hashn(9) > 0.6), "#b08a5a", tone=2, seam="none")


@shape("pao_de_queijo")
def sh_pao_de_queijo(ic, it):
    c0, c1 = it.c(0), it.c(1)
    for (x, y, r, dt) in ((16, 12.0, 6.8, 0), (9.5, 20.5, 7.0, 0), (22.5, 20.5, 7.0, 1)):
        ry = r * 0.86
        m = ic.ell(x, y, r, ry, c0, mat="organic", noise=0.14, dt=dt)
        ic.fill(m & ic.m_ell(x, y + ry - 1.4, r * 0.82, 1.6), c0, tone=3, seam="none")  # browned base
        crack = ic.m_line(x - 4, y - 1, x - 1, y - 3) | ic.m_line(x - 1, y - 3, x + 3, y - 2) | \
            ic.m_line(x + 1, y - 3, x + 2, y)
        ic.fill(crack & m, c1, tone=0, seam="none")
        ic.fill(g.nb(crack, 0, -1) & m & ~crack, c0, tone=3, seam="none")


@shape("pastel")
def sh_pastel(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = g.Fr(16, 16, -12)
    m = ic.rect(-12.5, -7.5, 12.5, 7.5, c0, r=2.5, fr=F, mat="organic", sh="sph", p=4.0, noise=0.1)
    U, V = _u(ic, F)
    inner = ic.m_rect(-10.6, -5.6, 10.6, 5.6, r=1.5, fr=F)
    border = m & ~inner
    ticks = border & (((np.abs(V) > 5.6) & (np.floor(U) % 2 == 0)) |
                      ((np.abs(U) > 10.6) & (np.floor(V) % 2 == 0)))
    ic.fill(ticks, c1, tone=2, seam="none")
    ic.fill(g.nb(inner, 0, -1) & inner & ~g.nb(inner, 0, 1), c0, tone=1, seam="none")
    for (u, v, r) in ((-6.5, -2.0, 2.0), (1.5, 0.8, 2.6), (7.0, -2.6, 1.5), (-2.5, 3.2, 1.4), (6.8, 2.8, 1.2)):
        bm = ic.m_ell(u, v, r, r * 0.75, F) & inner
        ic.fill(bm, c0, "organic", n=ic.n_sph(u, v, r, r * 0.75, F), seam="shadow", cont=1.4)


@shape("esfiha")
def sh_esfiha(ic, it):
    c0, c1 = it.c(0), it.c(1)
    side = ic.m_ell(16, 19.0, 13.5, 8.5)
    ic.fill(side, c0, "organic", n=ic.n_sph(16, 19, 13.5, 8.5), dt=1)
    top = ic.m_ell(16, 16.8, 13.5, 8.6)
    ic.fill(top, c0, "organic", n=ic.n_sph(16, 16.8, 13.5, 8.6, p=2.5), noise=0.06)
    ic.fill(top & ~g.nb(top, 0, -2), c0, tone=1, seam="none")  # rim catches the light
    meat = ic.m_ell(16, 16.6, 10.2, 6.0)
    ic.fill(meat, c1, "organic", n=ic.n_sph(16, 16, 10.2, 6.0), noise=0.32, seam="shadow")
    h = ic.hashn(6)
    ic.fill(meat & (h > 0.86), "#a8583a", tone=1, seam="none")   # tomato
    ic.fill(meat & (h < 0.07), g.LEAF_L, tone=2, seam="none")    # parsley


@shape("brigadeiro")
def sh_brigadeiro(ic, it):
    c0, c1 = it.c(0), it.c(1)
    cup = "#7a3a3a"
    ic.poly([(4.5, 17), (27.5, 17), (25, 22), (7, 22)], cup, mat="paper", dt=1)
    ball = ic.ell(16, 13.5, 9.5, 9.0, c0, mat="matte", noise=0.1)
    h = ic.hashn(2)
    spr = ball & (h > 0.78)
    ic.fill(spr | (g.nb(spr, -1, 1) & ball & (h > 0.5)), c1, tone=0, seam="none")
    ic.fill(ball & (h < 0.10), c1, tone=2, seam="none")
    # paper cup in front: scalloped rim, pleats
    pts = [(5, 19)]
    for k in range(12):
        pts.append((6 + k * 2 + 1, 17.6 if k % 2 == 0 else 19.4))
    pts += [(27, 19), (24.5, 28.5), (7.5, 28.5)]
    front = ic.poly(pts, cup, mat="paper", sh="cylx")
    ic.fill(front & ((ic.PX % 2) == 0), cup, tone=3, seam="none")
    ic.fill(front & ~g.nb(front, 0, -1), cup, tone=1, seam="none")


@shape("acai")
def sh_acai(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.seg(20, 9, 26, 1.5, 0.9, g.BONE, mat="plastic")                       # spoon
    cup = ic.poly([(6.5, 11), (25.5, 11), (23, 29), (9, 29)], c0, mat="plastic", sh="cylx")
    ic.fill(cup & (ic.Y < 13.5), c1, "plastic", n=ic.n_cylx(16, 9.5), seam="none")
    ic.fill(cup & (np.abs(ic.X - 9.2) < 0.6) & (ic.Y > 14) & (ic.Y < 27), c1, tone=0, seam="none")
    heap = ic.m_ell(16, 10.5, 9.5, 3.0) | (ic.m_ell(15, 9.5, 7.0, 3.6) & (ic.Y < 10.5))
    ic.fill(heap, "#9a7a4a", "stone", n=ic.n_sph(15, 9, 9.5, 4), noise=0.35)
    for (x, y) in ((11.5, 9.0), (18.5, 8.2)):
        b = ic.ell(x, y, 2.4, 1.5, "#d6c89a", mat="matte", seam="full")
        ic.fill(ic.m_ell(x, y, 0.8, 0.5) & b, "#a8925a", tone=2, seam="none")


@shape("pacoca")
def sh_pacoca(ic, it):
    c0, c1 = it.c(0), it.c(1)
    cx, hw, ytop, ybot, ry = 14, 8.5, 9, 25, 3.0
    body = ic.m_rect(cx - hw, ytop, cx + hw, ybot) | ic.m_ell(cx, ybot, hw, ry)
    ic.fill(body, c0, "stone", n=ic.n_cylx(cx, hw), noise=0.28)
    top = ic.m_ell(cx, ytop, hw, ry)
    ic.fill(top, c1, "stone", n=ic.n_sph(cx, ytop, hw * 2, ry * 2), noise=0.35, seam="shadow")
    ic.fill(top & (ic.hashn(8) > 0.8), c0, tone=3, seam="none")
    # paper wrapper on the lower half with a printed red stripe
    wrap = (ic.m_rect(cx - hw - 0.4, 17, cx + hw + 0.4, ybot) | ic.m_ell(cx, ybot, hw + 0.4, ry)) & \
        ~ic.m_ell(cx, 17, hw + 0.4, ry)
    ic.fill(wrap, g.PAPER, "paper", n=ic.n_cylx(cx, hw))
    stripe = (ic.m_rect(cx - hw - 1, 20.5, cx + hw + 1, 22.5) | ic.m_ell(cx, 22.5, hw + 1, ry)) & \
        ~ic.m_ell(cx, 20.5, hw + 1, ry)
    ic.fill(wrap & stripe, "#8c3a3a", "paper", n=ic.n_cylx(cx, hw), seam="none")
    ic.fill(wrap & ((ic.PX % 3) == 0) & (ic.Y < 20), g.PAPER, tone=3, seam="none")
    # broken crumbs beside it
    for (x, y, r) in ((25.5, 25.5, 2.6), (28.5, 22.5, 1.6), (24.5, 21.0, 1.3)):
        ic.ell(x, y, r, r * 0.8, c0, mat="stone", noise=0.3)


@shape("torresmo")
def sh_torresmo(ic, it):
    c0, c1 = it.c(0), it.c(1)
    for (x, y, w, hgt, dt) in ((12, 7, 15, 10, 1), (4, 14, 16, 11, 0), (17, 17, 12, 10, 0)):
        body = ic.m_rect(x, y + 3, x + w, y + hgt, r=1.5)
        ic.fill(body, c0, "organic", n=ic.n_cyly(y + hgt / 2 + 1, hgt / 2 + 2), dt=dt, noise=0.12)
        ic.fill(body & ic.m_rect(x, y + hgt - 3.2, x + w, y + hgt - 2.2), "#7a4a32", tone=2, seam="none")
        top = ic.m_ell(x + w * 0.28, y + 3.2, w * 0.32, 3.0) | ic.m_ell(x + w * 0.7, y + 2.8, w * 0.34, 3.2) | \
            ic.m_ell(x + w * 0.5, y + 3.6, w * 0.48, 2.6)
        ic.fill(top, c1, "organic", n=ic.n_sph(x + w / 2, y + 3, w / 2, 3.4), dt=dt, noise=0.2,
                seam="shadow")
        blis = top & (ic.hashn(x) > 0.72)
        ic.fill(blis, c1, tone=0, seam="none")
        ic.fill(g.nb(blis, -1, -1) & top & ~blis, c1, tone=3, seam="none")


@shape("mortadela")
def sh_mortadela(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = g.Fr(16, 16, -28)
    U, V = _u(ic, F)
    body = ic.m_rect(-9, -7.2, 11, 7.2, fr=F) | ic.m_ell(11, 0, 3.2, 7.2, F)
    ic.fill(body, c0, "plastic", n=ic.n_cyl(F, 0, 7.2))
    net = body & ((((np.floor(U + V)) % 4) == 0) | (((np.floor(U - V)) % 4) == 0))
    ic.fill(net, c0, tone=4, seam="none", keep=True)
    # string tied at the round end
    ic.fill(ic.m_ell(14.6, 0, 1.0, 2.2, F), g.ROPE, tone=2, seam="full")
    x0, y0 = F.pt(15.5, 0)
    ic.line(x0, y0, x0 + 3, y0 - 3, g.ROPE, tone=2)
    # the cut face at the near end: pink with white fat cubes
    face = ic.m_ell(-9, 0, 3.0, 7.2, F)
    ic.fill(face, c0, tone=1, seam="none")
    meat = ic.m_ell(-9, 0, 2.3, 6.4, F)
    ic.fill(meat, c1, "matte", n=ic.n_sph(-9, 0, 4, 9, F), seam="none")
    ic.fill(meat & (ic.hashn(12) > 0.84), g.BONE, tone=1, seam="none")


@shape("pipoca")
def sh_pipoca(ic, it):
    c0, c1 = it.c(0), it.c(1)
    # paper bag, wider at the top, with red stripes
    bag = ic.poly([(7, 13), (25, 13), (22.5, 29.5), (9.5, 29.5)], g.PAPER, mat="paper", sh="cylx")
    half = 9.0 - (ic.Y - 13) * (2.5 / 16.5)
    k = (ic.X - 16) / np.maximum(half, 1) * 3.0
    ic.fill(bag & ((np.floor(k + 10) % 2) == 0), c1, "paper", n=ic.n_cylx(16, 9), seam="none")
    ic.fill(bag & (ic.Y >= 28), g.PAPER, tone=3, seam="none")
    puffs = ((8.5, 12.5, 2.9), (23.5, 12.5, 2.8), (12.5, 10.5, 3.2), (19.5, 10.0, 3.3), (16, 12.5, 3.0),
             (10.5, 6.5, 2.8), (16.0, 5.5, 3.1), (21.5, 7.0, 2.7), (13.0, 2.5, 2.2), (19.0, 2.8, 2.0))
    for (x, y, r) in puffs:
        ic.ell(x, y, r, r * 0.9, c0, mat="organic", seam="full", noise=0.15)
    for (x, y) in ((11, 11), (19, 9), (15, 5), (22, 12), (17, 3)):
        ic.px(x, y, "#a8823a", tone=2)


# ============================================================ fruit & roots
@shape("manga")
def sh_manga(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = g.Fr(16, 17, -32)
    m = ic.m_ell(0.5, 0, 12.5, 8.8, F) | ic.m_ell(-2, 1.4, 10.5, 8.6, F)
    n = ic.n_sph(-0.5, 0.4, 13, 9.6, F)
    ic.fill(m, c0, "plastic", n=n)
    U, V = _u(ic, F)
    green = m & (U + 2.5 * (ic.hashn(1) - 0.5) > 4.5)
    ic.fill(green, c1, "plastic", n=n, seam="none")
    blush = m & (U - V * 0.6 + 2.0 * (ic.hashn(2) - 0.5) < -8)
    ic.fill(blush, "#9a4a32", "plastic", n=n, seam="none")
    ic.fill(m & (ic.hashn(3) > 0.94), c0, tone=0, seam="none", keep=True)  # lenticels
    sx, sy = F.pt(12.5, -1.5)
    ic.seg(sx, sy, sx + 2.0, sy - 2.6, 0.8, g.WOOD_D, mat="wood")


@shape("abacaxi")
def sh_abacaxi(ic, it):
    c0, c1 = it.c(0), it.c(1)
    for (x1, y1, r) in ((16, 1.0, 1.7), (11.5, 3.0, 1.5), (20.5, 3.0, 1.5), (8.0, 7.0, 1.4), (24.0, 7.0, 1.4),
                        (13.5, 2.0, 1.4), (18.5, 2.0, 1.4)):
        ic.seg(16, 13, x1, y1, r, c1, r1=0.5, mat="organic")
    body = ic.ell(16, 21, 8.2, 9.5, c0, mat="organic")
    d1 = ((ic.PX + ic.PY) % 4) == 0
    d2 = ((ic.PX - ic.PY) % 4) == 0
    ic.shade(body & (d1 | d2), 1)
    eye = body & (((ic.PX + ic.PY) % 4) == 2) & (((ic.PX - ic.PY) % 4) == 2)
    ic.fill(eye, "#6b5a2a", tone=1, seam="none")


@shape("coco")
def sh_coco(ic, it):
    c0, c1 = it.c(0), it.c(1)
    m = ic.m_ell(16, 18, 11.5, 10.5) | ic.m_poly([(8, 13), (16, 5.0), (24, 13)])
    n = ic.n_sph(16, 16.5, 11.5, 12, p=1.3)
    ic.fill(m, c0, "plastic", n=n)
    for (x0, x1) in ((16, 11), (16, 22)):
        ic.fill(ic.m_line(x0, 7, x1, 26) & m, c0, tone=3, seam="none", keep=True)
    ic.fill(m & (ic.Y > 25) & (ic.hashn(5) > 0.7), c0, tone=4, seam="none")
    for (x, y) in ((13.5, 6.5), (18.5, 6.5), (16, 7.8)):
        ic.ell(x, y, 2.4, 1.3, "#8a7a4a", mat="organic")
    ic.ell(16, 5.4, 1.5, 1.1, "#5a4a32", mat="organic")


@shape("coco_aberto")
def sh_coco_aberto(ic, it):
    c0, c1 = it.c(0), it.c(1)
    shell = (ic.m_ell(16, 14, 13, 12) & (ic.Y >= 14)) | ic.m_ell(16, 14, 13, 5.2)
    ic.fill(shell, c0, "plastic", n=ic.n_sph(16, 14, 13, 12))
    rim = ic.m_ell(16, 14, 12.5, 4.8)
    ic.fill(rim, "#8a7a5a", tone=2, seam="none")
    flesh = ic.m_ell(16, 14, 11.6, 4.2)
    ic.fill(flesh, c1, tone=1, seam="none")
    cav = ic.m_ell(16, 14.6, 9.0, 3.0)
    ic.fill(cav, c1, tone=3, seam="none")
    ic.fill((cav & ~g.nb(cav, 0, 1)) | (cav & (ic.X > 21)), c1, tone=2, seam="none")
    chunk = ic.poly([(19, 23.5), (27.5, 20.5), (29.5, 25), (22, 29)], c1, mat="matte", sh="sph")
    ic.fill(chunk & (~g.nb(chunk, 0, -1) | ~g.nb(chunk, 1, 0)), "#6b5a3a", tone=2, seam="none")


@shape("mandioca")
def sh_mandioca(ic, it):
    c0, c1 = it.c(0), it.c(1)
    # a smaller root behind, then the big one with its cut end
    ic.tube([(28, 13), (22, 17.5), (16, 22), (11.5, 27)], [3.4, 3.2, 2.4, 0.9], c0, mat="organic", dt=1,
            noise=0.25)
    pts = [(23, 6.5), (18, 11.5), (12, 18), (7, 23.5), (3.5, 28.5)]
    m = ic.tube(pts, [4.6, 4.4, 3.6, 2.4, 0.9], c0, mat="organic", noise=0.25)
    F = g.Fr(23, 6.5, 45)
    U, V = _u(ic, F)
    rings = m & ((np.floor(V) % 5) == 0)
    ic.fill(rings, c0, tone=4, seam="none")
    face = ic.m_ell(0, -0.4, 4.6, 1.9, F)
    ic.fill(face, "#a86a5a", tone=1, seam="full")
    ic.fill(ic.m_ell(0, -0.4, 3.7, 1.3, F), c1, tone=1, seam="none")
    ic.fill(ic.m_ell(0, -0.4, 0.9, 0.5, F), c1, tone=3, seam="none")


# ============================================================ drinks
@shape("caipirinha")
def sh_caipirinha(ic, it):
    c0, c1 = it.c(0), it.c(1)
    gl = "#9aa6a4"
    ic.seg(19, 11, 24.5, 1.5, 0.9, "#a88a5a", mat="plastic")          # straw (behind the rim)
    gm = ic.poly([(6, 9), (26, 9), (24.5, 29), (7.5, 29)], gl, mat="glass", sh="cylx")
    liq = gm & (ic.Y > 12) & (ic.Y < 26.2)
    ic.fill(liq, c0, "glass", n=ic.n_cylx(16, 9.5), seam="none")
    for (x, y) in ((10.5, 13.5), (17, 12.6)):
        ic.rect(x, y, x + 5, y + 4.5, g.BONE, mat="glass", seam="full", cont=0.7)
    for (x, y, r) in ((12, 21.5, 3.6), (20, 20.5, 3.4)):
        w = ic.m_ell(x, y, r, r * 0.8) & (ic.Y > y - 0.6)
        ic.fill(w, c1, "plastic", n=ic.n_sph(x, y, r, r), seam="full")
        ic.fill(ic.m_ell(x, y + 0.2, r - 1.0, r * 0.8 - 1.0) & w, "#a8b870", tone=1, seam="none")
    ic.fill(liq & ((ic.PX + 2 * ic.PY) % 9 == 0), c0, tone=0, seam="none")  # crushed sugar sparkle
    ic.fill(gm & (ic.Y >= 26.2), gl, tone=3, seam="none")
    ic.fill(ic.m_ell(16, 9, 10, 1.4) & gm, gl, tone=0, seam="none")
    ic.fill(gm & (np.abs(ic.X - 8.6) < 0.6) & (ic.Y > 10) & (ic.Y < 26), gl, tone=0, seam="none")


@shape("copo_plastico")
def sh_copo_plastico(ic, it):
    c0, c1 = it.c(0), it.c(1)
    cane = "#8a9a5a"
    m = ic.seg(24.5, 29.5, 27.5, 3.5, 2.0, cane, mat="organic")
    for y in (8, 14, 20, 26):
        ic.fill(ic.m_rect(20, y, 31, y + 1) & m, cane, tone=4, seam="none")
    ic.seg(27.5, 3.5, 30.5, 0.5, 0.8, g.LEAF, r1=0.4, mat="organic")
    cup = ic.poly([(6, 7.5), (21, 7.5), (19.5, 29.5), (7.5, 29.5)], c1, mat="plastic", sh="cylx")
    juice = cup & (ic.Y > 10.5)
    ic.fill(juice, c0, "glass", n=ic.n_cylx(13.5, 7.5), seam="none")
    foam = cup & (ic.Y > 8.5) & (ic.Y <= 11.5)
    ic.fill(foam, "#d6d2b0", tone=1, seam="none")
    ic.fill(foam & (ic.hashn(4) > 0.7), "#d6d2b0", tone=3, seam="none")
    ic.fill(cup & ((ic.PX % 3) == 0) & (ic.Y > 12), c0, tone=1, seam="none", keep=True)  # ribs
    ic.fill(ic.m_rect(6, 7.5, 21, 8.6) & cup, c1, tone=0, seam="none")


@shape("caneca")
def sh_caneca(ic, it):
    c0, c1 = it.c(0), it.c(1)
    rim = "#3a4a52"
    hm = g.annulus(ic, 22.5, 18.5, 5.4, 2.8, ry_out=5.8, ry_in=3.2) & (ic.X > 20)
    ic.fill(hm, c0, "plastic", n=ic.n_sph(22.5, 18.5, 5.4, 5.8))
    cx, hw = 14, 9
    body = ic.m_rect(cx - hw, 10, cx + hw, 27) | ic.m_ell(cx, 27, hw, 2.4)
    ic.fill(body, c0, "plastic", n=ic.n_cylx(cx, hw))
    ic.fill(g.ring_lower(ic, cx, 27, hw, 2.4, th=1.2) & body, rim, tone=2, seam="none")
    top = ic.m_ell(cx, 10, hw, 2.6)
    ic.fill(top, rim, tone=1, seam="shadow")
    cof = ic.m_ell(cx, 10.4, hw - 1.3, 1.6)
    ic.fill(cof, c1, tone=3, seam="none")
    ic.fill(cof & ic.m_ell(cx - 2, 10.2, 3, 0.8), c1, tone=1, seam="none")
    for (x, y) in ((9, 20), (10, 20), (17, 15)):
        ic.px(x, y, g.BLACK, tone=2)


# ============================================================ objects
@shape("botijao")
def sh_botijao(ic, it):
    c0, c1 = it.c(0), it.c(1)
    cx, hw = 16, 9.5
    foot = ic.m_rect(8.5, 25, 23.5, 29.5) | ic.m_ell(cx, 29.5, 7.5, 1.4)
    ic.fill(foot, c1, "metal", n=ic.n_cylx(cx, 7.5), dt=1)
    ic.fill(foot & ic.m_rect(11, 27.5, 21, 29.8), c1, tone=4, seam="none")
    body = ic.m_rect(cx - hw, 12, cx + hw, 24.5) | ic.m_ell(cx, 12, hw, 4.8) | ic.m_ell(cx, 24.5, hw, 2.8)
    ic.fill(body, c0, "plastic", n=ic.n_cylx(cx, hw))
    dome = ic.m_ell(cx, 12, hw, 4.8) & (ic.Y < 12)
    ic.fill(dome, c0, "plastic", n=ic.n_sph(cx, 12.2, hw, 5.2), seam="none")
    ic.shade(g.ring_lower(ic, cx, 18.5, hw, 2.6) & body, 1)
    # collar (alca) protecting the valve, with two hand holes
    collar = ic.m_rect(10.5, 3.5, 21.5, 10) | ic.m_ell(cx, 10, 5.5, 1.5)
    ic.fill(collar, c1, "metal", n=ic.n_cylx(cx, 5.5))
    ic.cut(ic.m_rect(12.0, 5.2, 14.6, 7.6) | ic.m_rect(17.4, 5.2, 20.0, 7.6))
    ic.rect(14.8, 1.8, 17.2, 5.0, g.BRASS, mat="metal", sh="cylx")
    # hazard label
    ic.rect(11.5, 15.5, 20.5, 22.0, g.PAPER, mat="paper", seam="full")
    g.picto(ic, "fire", 14, 16, "#8c3a2a")


@shape("rojao")
def sh_rojao(ic, it):
    c0, c1 = it.c(0), it.c(1)
    F = g.D45(15, 17)
    g.dseg(ic, F, -16, 2, 0.75, g.WOOD_L, v=2.9, mat="wood")
    tube = g.dseg(ic, F, -4, 8, 2.9, c0, mat="paper", cap=False)
    U, V = _u(ic, F)
    for u0 in (-1.5, 3.5):
        ic.fill(tube & (U >= u0) & (U < u0 + 1.3), c1, "paper", n=ic.n_cyl(F, 0, 2.9), seam="none")
    ic.poly([F.pt(7.6, -2.9), F.pt(13, 0), F.pt(7.6, 2.9)], c1, mat="paper", sh="flat", seam="full")
    ic.fill(ic.m_poly([F.pt(7.6, -2.9), F.pt(13, 0), F.pt(10, 0)]), c1, tone=1, seam="none")
    ic.fill(ic.m_ell(-4, 0, 0.8, 2.9, F), c0, tone=4, seam="none")
    x0, y0 = F.pt(-4.4, 0)
    ic.poly_line([(x0, y0), (x0 - 2, y0 + 1), (x0 - 3, y0 + 3), (x0 - 2, y0 + 5)], g.DARK, tone=2)
    for u in (-2.5, 6.0):
        sx, sy = F.pt(u, 2.6)
        ic.px(sx, sy, g.ROPE, tone=1)


@shape("apito")
def sh_apito(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.tube([(5, 14), (4, 8), (8, 3.5), (14, 3.0), (17.5, 6.5), (18.5, 11)], 0.9, c1, mat="cloth")
    ic.fill(g.annulus(ic, 5.0, 15.0, 2.4, 1.1), c0, "metal", n=ic.n_sph(5, 15, 2.4, 2.4))
    ic.rect(6, 12.5, 19, 17.5, c0, mat="metal", sh="cyly")
    ic.ell(21, 18.5, 7.5, 7.0, c0, mat="metal")
    ic.fill(g.annulus(ic, 21, 18.5, 5.2, 4.2), c0, tone=3, seam="none")
    ic.fill(ic.m_rect(14.5, 12.0, 18.0, 13.4), g.DARK, tone=4, seam="none")
    ic.fill(ic.m_rect(6, 12.5, 8, 17.5), c0, tone=1, seam="none")


@shape("pandeiro")
def sh_pandeiro(ic, it):
    c0, c1 = it.c(0), it.c(1)
    cx, cy, rx, ry, depth = 16, 13.5, 13.5, 8.5, 5
    side = ic.m_ell(cx, cy + depth, rx, ry) | ic.m_rect(cx - rx, cy, cx + rx, cy + depth)
    ic.fill(side, c0, "wood", n=ic.n_cylx(cx, rx))
    head = ic.m_ell(cx, cy, rx, ry)
    ic.fill(head, c0, tone=1, seam="shadow")
    skin = ic.m_ell(cx, cy, rx - 1.4, ry - 1.1)
    ic.fill(skin, c1, "paper", n=ic.n_sph(cx - 3, cy - 2, rx * 1.4, ry * 1.4), seam="none")
    ic.fill(skin & (ic.hashn(7) > 0.9), c1, tone=3, seam="none")
    for a in (20, 58, 90, 122, 160):
        t = np.radians(a)
        x, y = cx + rx * 0.98 * np.cos(t), cy + ry * 0.98 * np.sin(t) + depth * 0.55
        ic.fill(ic.m_rect(x - 2.2, y - 1.4, x + 2.2, y + 1.4), g.DARK, tone=3, seam="none")
        ic.ell(x - 0.6, y, 1.5, 1.3, g.STEEL_L, mat="metal", seam="none")
        ic.ell(x + 0.9, y + 0.2, 1.3, 1.2, g.STEEL, mat="metal", seam="none")


@shape("rede")
def sh_rede(ic, it):
    c0, c1, c2 = it.c(0), it.c(1), it.c(2)
    X, Y = ic.X, ic.Y
    k = np.clip(1 - ((X - 16) / 12.5) ** 2, 0, 1)
    far = 7.5 + 5.0 * k            # far edge of the cloth (its inside shows above the near edge)
    near = 9.0 + 8.5 * k           # near edge
    bot = near + 3.5 + 6.0 * k     # bottom of the sagging cloth
    span = (X >= 3.5) & (X <= 28.5)
    inner = span & (Y >= far) & (Y < near)
    outer = span & (Y >= near) & (Y <= bot)
    cols = (c0, c2, c1, c2)
    ob = np.floor((Y - near) / np.maximum(bot - near, 1) * 4).astype(int).clip(0, 3)
    ib = np.floor((Y - far) / np.maximum(near - far, 1) * 4).astype(int).clip(0, 3)
    for b, col in enumerate(cols):
        ic.fill(inner & (ib == b), col, "cloth", tone=1, seam="none")
        ic.fill(outer & (ob == b), col, "cloth", n=ic.n_cylx(16, 13), seam="none")
    ic.fill(inner & (Y >= near - 1.0), c0, tone=4, seam="none")       # shade under the near rim
    ic.fill(outer & ~g.nb(outer, 0, -1), c2, tone=0, seam="none")      # the near rim
    edge = outer & ~g.nb(outer, 0, 1)
    fringe = (g.nb(edge, 0, -1) | g.nb(edge, 0, -2)) & ~(inner | outer) & (X > 6) & (X < 26) & \
        ((ic.PX % 2) == 0)
    ic.fill(fringe, c2, tone=2, seam="none")
    for (rx, sx) in ((1.0, 3.5), (31.0, 28.5)):
        for ty in (7.8, 9.4, 11.0):
            ic.line(rx, 4.5, sx, ty, g.ROPE, tone=2)
        ic.fill(g.annulus(ic, rx, 3.5, 1.8, 0.8), g.STEEL, "metal", n=ic.n_sph(rx, 3.5, 1.8, 1.8))


@shape("filtro_barro")
def sh_filtro_barro(ic, it):
    c0, c1 = it.c(0), it.c(1)
    cx = 15
    low = ic.m_rect(cx - 9, 17, cx + 9, 27.5) | ic.m_ell(cx, 27.5, 9, 2.2)
    ic.fill(low, c0, "matte", n=ic.n_cylx(cx, 9), noise=0.06)
    up = ic.m_rect(cx - 8, 8, cx + 8, 17) | ic.m_ell(cx, 17, 8, 2.0)
    ic.fill(up, c0, "matte", n=ic.n_cylx(cx, 8), noise=0.06)
    ic.fill(ic.m_ell(cx, 17.2, 8.6, 2.0) & ~ic.m_ell(cx, 16.2, 8.6, 2.0) & low, c0, tone=4, seam="none")
    lid = ic.m_ell(cx, 8, 8.6, 2.6) | (ic.m_ell(cx, 7.8, 7.4, 4.0) & (ic.Y < 8))
    ic.fill(lid, c0, "matte", n=ic.n_sph(cx, 7, 8.6, 4.0))
    ic.ell(cx, 3.6, 2.2, 1.7, c0, mat="matte")
    band = (ic.m_rect(cx - 9, 20.5, cx + 9, 23.0) | ic.m_ell(cx, 23.0, 9, 2.2)) & ~ic.m_ell(cx, 20.5, 9, 2.2)
    ic.fill(band & low, c1, "matte", n=ic.n_cylx(cx, 9), seam="none")
    ic.fill(band & low & ((ic.PX % 3) == 1), c0, tone=2, seam="none")
    ic.rect(22.5, 22.5, 27.5, 24.5, c1, mat="plastic", sh="cyly")
    ic.rect(26.0, 24.0, 28.0, 27.0, c1, mat="plastic", sh="cylx")
    ic.rect(26.5, 20.5, 27.5, 22.8, c1, mat="plastic", dt=1)


@shape("estilingue")
def sh_estilingue(ic, it):
    c0, c1 = it.c(0), it.c(1)
    ic.tube([(15.5, 30), (15.5, 18.5)], [2.2, 2.3], c0, mat="wood")
    ic.tube([(15.5, 19.5), (11.5, 13), (8.5, 4.5)], [2.2, 1.8, 1.5], c0, mat="wood")
    ic.tube([(15.5, 19.5), (19.5, 13), (22.5, 4.5)], [2.2, 1.8, 1.5], c0, mat="wood")
    for y in (23.5, 25.5, 27.5):
        ic.fill(ic.m_rect(13, y, 18, y + 1) & ic.filled, c1, tone=3, seam="none")
    for (x0, y0, x1, y1) in ((8.5, 5, 14, 11.5), (22.5, 5, 17, 11.5)):
        ic.seg(x0, y0, x1, y1, 0.75, "#8c4a32", mat="rubber")
    ic.ell(15.5, 12.2, 3.2, 1.9, "#6b4a32", mat="leather")
    ic.ell(15.5, 11.6, 1.4, 1.0, g.STEEL, mat="stone", seam="none")


# ============================================================ variants of shared shapes
@variant("bowl", ["feijoada", "mandioca_cozida"])
def var_bowl(ic, it, orig):
    c0, c1 = it.c(0), it.c(1)
    body = ic.m_ell(16, 15, 13.5, 12) & (ic.Y > 15)
    ic.fill(body, c1, "matte", n=ic.n_sph(16, 15, 13.5, 12))
    ic.rect(11, 25.5, 21, 28, c1, mat="matte", dt=1)
    ic.fill(ic.m_ell(16, 15, 13.5, 4.5), c1, tone=1, seam="none")
    if it.id == "feijoada":
        heap = ic.m_ell(16, 15.3, 11.5, 3.4) | (ic.m_ell(16, 14.5, 10.5, 4.5) & (ic.Y < 15.3))
        ic.fill(heap, c0, "organic", n=ic.n_sph(16, 13.5, 11.5, 5))
        ic.fill(heap & ((ic.PX + ic.PY) % 2 == 0) & (ic.hashn(3) > 0.45), c0, tone=1, seam="none")
        for (x, y) in ((10.5, 13.0), (17.5, 11.8)):
            s = ic.ell(x, y, 2.4, 1.5, "#8c4a3a", mat="organic", seam="full")
            ic.fill(ic.m_ell(x, y, 1.1, 0.6) & s, "#b07a6a", tone=1, seam="none")
        ic.rect(20.5, 12.5, 24, 15, "#c9a88a", mat="organic", seam="full")
        ic.poly([(13, 15.5), (15.5, 13.5), (17, 14), (14.5, 16)], g.LEAF, mat="organic", seam="full")
        orange = ic.m_ell(26.5, 12.5, 3.6, 3.6) & (ic.Y < 13.6)
        ic.fill(orange, "#c28a3e", "organic", n=ic.n_sph(26.5, 12.5, 3.6, 3.6))
        ic.fill(ic.m_ell(26.5, 12.8, 2.6, 2.6) & orange, "#d6a85a", tone=1, seam="none")
    else:
        food = ic.m_ell(16, 15.3, 11.5, 3.3)
        ic.fill(food, "#d6c89a", tone=3, seam="none")
        for (x0, y0, x1, y1) in ((7, 15, 14, 11.5), (12, 15.5, 20, 13), (18, 15, 25, 12), (10, 12, 17, 10)):
            ic.seg(x0, y0, x1, y1, 1.9, c0, mat="organic", seam="full")
        ic.rect(14, 9.2, 17.5, 11.4, "#d6b85a", mat="plastic", seam="full")
    ic.fill(ic.m_ell(16, 15, 13.5, 4.5) & ~ic.m_ell(16, 15, 12.5, 3.6) & (ic.Y > 14.5), c1, tone=0,
            seam="none")


@variant("can", ["guarana"])
def var_can_guarana(ic, it, orig):
    c0, c1 = it.c(0), it.c(1)
    m = ic.m_rect(10, 6, 22, 27) | ic.m_ell(16, 27, 6, 1.6)
    ic.fill(m, c0, "plastic", n=ic.n_cylx(16, 6))
    ic.fill((ic.m_rect(10, 25, 22, 27) | ic.m_ell(16, 27, 6, 1.6)) & m, g.STEEL, "metal",
            n=ic.n_cylx(16, 6), seam="none")
    ic.poly([(11, 3.6), (21, 3.6), (22, 6.4), (10, 6.4)], g.STEEL, mat="metal", sh="cylx", seam="none")
    ic.fill(ic.m_ell(16, 3.8, 5, 1.5), g.STEEL_L, tone=1, seam="shadow")
    ic.pxs([(15, 3), (16, 3), (17, 4)], g.DARK, tone=3)
    ic.fill(ic.m_rect(10, 20, 22, 22.5) & m, c1, "plastic", n=ic.n_cylx(16, 6), seam="none")
    fruit = ic.ell(16, 14.5, 3.4, 3.2, "#8c3a2a", mat="plastic", seam="full")
    ic.fill(ic.m_ell(16, 14.8, 2.0, 1.9) & fruit, g.BONE, tone=1, seam="none")
    ic.fill(ic.m_ell(16, 14.9, 0.9, 0.9) & fruit, g.BLACK, tone=2, seam="none")
    ic.poly([(17, 11.5), (20, 9.0), (21, 10.0), (18.5, 12)], g.LEAF_L, mat="organic", seam="full")


@variant("bottle", ["cerveja_garrafa"])
def var_bottle_beer(ic, it, orig):
    c0, c1 = it.c(0), it.c(1)
    w = g._bottle(ic, 16, 5, 29.5, 6.5, 2.0, 15, 10, c0)
    ic.rect(13.6, 2.5, 18.4, 5.4, g.STEEL, mat="metal", sh="cylx")
    ic.fill(ic.m_rect(13.6, 4.6, 18.4, 5.4) & ((ic.PX % 2) == 0), g.STEEL, tone=4, seam="none")
    ic.fill(ic.m_rect(9.5, 18.5, 22.5, 25.5) & w, c1, "paper", n=ic.n_cylx(16, 6.5), seam="none")
    ic.fill(ic.m_ell(16, 21.5, 3.6, 2.2) & w, "#8c3a2a", tone=2, seam="none")
    ic.fill(ic.m_rect(11.5, 24, 20.5, 24.8) & w, c1, tone=4, seam="none")
    ic.fill(ic.m_rect(14, 11, 18, 13.5) & w, c1, "paper", n=ic.n_cylx(16, 2), seam="none")


@variant("sack", ["farofa", "milho_pipoca"])
def var_sack(ic, it, orig):
    c0 = it.c(0)
    orig(ic, it)
    rows = g.PICTO["corn" if it.id == "milho_pipoca" else "grain"]
    h, w = len(rows), max(len(r) for r in rows)
    ic.stamp(int(16 - w / 2), int(20 - h / 2), rows, [c0, c0, c0], keep=True)


@variant("coffee_tin", ["achocolatado"])
def var_tin_achocolatado(ic, it, orig):
    c0, c1 = it.c(0), it.c(1)
    lid = "#4a3a30"
    g._can(ic, 5, 27, 8, 25, 3.0, c1, c0, (10, 22), mat="plastic", lid=lid)
    ic.ell(16, 7, 11, 3.0, lid, mat="plastic", seam="shadow")
    ic.ell(16, 6.5, 2.5, 1.0, lid, sh="flat", tone=1, seam="none")
    mug = ic.m_rect(12, 13, 19, 20) | ic.m_ell(15.5, 20, 3.5, 1.0)
    ic.fill(mug, c1, tone=1, seam="none", keep=True)
    ic.fill(g.annulus(ic, 19.6, 16.4, 2.2, 1.0), c1, tone=1, seam="none", keep=True)
    ic.fill(ic.m_ell(15.5, 13.3, 3.2, 0.8), c0, tone=4, seam="none", keep=True)


@variant("fruit_round", ["limao"])
def var_limao(ic, it, orig):
    c0, c1 = it.c(0), it.c(1)
    F = g.Fr(13, 14, -22)
    m = ic.m_ell(0, 0, 9.5, 7.6, F) | ic.m_ell(-9.6, 0, 1.6, 1.3, F) | ic.m_ell(9.6, 0, 1.6, 1.3, F)
    ic.fill(m, c0, "plastic", n=ic.n_sph(0, 0, 10, 7.8, F), noise=0.12)
    ic.shade(m & (ic.hashn(5) > 0.9), 1)
    ic.ell(22.5, 22.5, 7.0, 6.4, c0, mat="plastic")
    flesh = ic.m_ell(22.5, 22.2, 5.6, 5.0)
    ic.fill(flesh, "#a8b870", tone=1, seam="none")
    for a in range(0, 360, 45):
        t = np.radians(a)
        ic.fill(ic.m_line(22.5, 22.2, 22.5 + 5.2 * np.cos(t), 22.2 + 4.6 * np.sin(t)) & flesh, "#a8b870",
                tone=3, seam="none")
    ic.px(22.5, 22.2, "#d6d2b0", tone=1)
    ic.pxs([(7, 11), (8, 10)], c1, tone=0)
