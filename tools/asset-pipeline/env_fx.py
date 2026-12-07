"""Effects sprites (asset contract section 2.6) and the title background.

Hard-edged effects use binary alpha; light textures, rain, smoke and the
shadow blob use smooth alpha as the contract allows.
"""
import numpy as np
from PIL import Image, ImageDraw

from env_kit import fbm2, ihash, quantize, smooth, vnoise2, vnoise2a

FIRE = np.array([[96, 26, 10], [168, 56, 16], [212, 100, 28], [240, 156, 56], [255, 214, 120], [255, 244, 206]], float)


def rgba(rgb, mask, quant=True):
    h, w = mask.shape
    out = np.zeros((h, w, 4), np.uint8)
    if mask.any():
        out[mask, :3] = quantize(rgb[mask]) if quant else np.clip(rgb[mask], 0, 255).astype(np.uint8)
        out[mask, 3] = 255
    return out


def soft(rgb, alpha):
    out = np.zeros(alpha.shape + (4,), np.uint8)
    out[..., :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    out[..., 3] = np.clip(np.rint(alpha * 255), 0, 255).astype(np.uint8)
    out[out[..., 3] == 0, :3] = 0
    return out


def grid(w, h):
    y, x = np.mgrid[0:h, 0:w]
    return x + 0.5, y + 0.5


# --------------------------------------------------------------------------
def blood(i):
    w, h = 32, 16
    x, y = grid(w, h)
    rng = np.random.default_rng(200 + i)
    cx, cy = 16 + rng.uniform(-2, 2), 8 + rng.uniform(-1, 1)
    r = 4.5 + i * 0.9
    d = np.sqrt(((x - cx) / 2) ** 2 + (y - cy) ** 2)
    n = fbm2(x / 32, y / 16, 4, 3, 300 + i, periodic=False)
    m = d + (n - 0.5) * 5 < r / 2 + 1
    for k in range(4 + i):
        a = rng.uniform(0, 2 * np.pi)
        L = rng.uniform(r / 2, r / 2 + 6)
        px, py = cx + np.cos(a) * L * 2, cy + np.sin(a) * L
        rr = rng.uniform(0.6, 1.6)
        m |= (((x - px) / 2) ** 2 + (y - py) ** 2) < rr * rr
        for t in np.linspace(0.4, 1, 6):
            qx, qy = cx + np.cos(a) * L * 2 * t, cy + np.sin(a) * L * t
            m |= ((np.abs(x - qx) < 0.6) & (np.abs(y - qy) < 0.6)) & (rng.random() < 0.5)
    col = np.zeros((h, w, 3)) + (84, 12, 14)
    col = np.where((n > 0.55)[..., None], (60, 8, 10), col)
    hi = (ihash(x.astype(int), y.astype(int), seed=i) > 0.93) & (d < r / 2)
    col = np.where(hi[..., None], (126, 28, 26), col)
    return rgba(col, m)


def blood_trail(i):
    """Drag smear along world +x (screen down-right, _0) or +y (down-left, _1)."""
    w, h = 48, 24
    x, y = grid(w, h)
    if i == 1:
        x = w - x
    rng = np.random.default_rng(220 + i)
    ux, uy = 2 / np.sqrt(5), 1 / np.sqrt(5)
    sx, sy = x - 5, y - 4
    s = (sx * ux + sy * uy) / 40.0                  # 0..1 along the drag
    q = -sx * uy + sy * ux                          # perpendicular offset (px)
    width = 3.2 - 1.6 * s
    lane = np.floor(q + 6).astype(int)
    lane_len = 0.55 + 0.45 * ihash(lane, seed=230 + i)
    n = fbm2(x / 48, y / 24, 6, 2, 240 + i, periodic=False)
    m = (s > 0) & (s < lane_len) & (np.abs(q) < width) & (n > 0.18 + 0.4 * s)
    blob = (((x - 8) / 2.4) ** 2 + (y - 6) ** 2) < 9
    m |= blob & (n > 0.2)
    col = np.zeros((h, w, 3)) + (82, 12, 14)
    col = np.where(((n > 0.58) | (np.abs(q) < 0.8))[..., None], (58, 8, 10), col)
    if i == 1:
        m, col = m[:, ::-1][:, ::-1], col
    return rgba(col, m)


def glass_shards():
    w, h = 24, 12
    out = np.zeros((h, w, 3))
    m = np.zeros((h, w), bool)
    rng = np.random.default_rng(250)
    for k in range(14):
        px, py = rng.integers(1, w - 2), rng.integers(1, h - 1)
        c = [(150, 176, 176), (196, 210, 206), (90, 116, 120)][rng.integers(3)]
        shp = [(0, 0), (1, 0)] if rng.random() < 0.5 else [(0, 0), (1, 0), (0, 1)]
        if rng.random() < 0.3:
            shp = [(0, 0)]
        for dx, dy in shp:
            out[py + dy, px + dx] = c
            m[py + dy, px + dx] = True
    return rgba(out, m, quant=False)


def bullet_casing():
    c = np.array([[[110, 84, 40], [196, 166, 90], [176, 146, 72], [120, 92, 44]],
                  [[80, 60, 30], [150, 120, 60], [140, 110, 54], [86, 64, 32]]], float)
    return rgba(c, np.ones((2, 4), bool), quant=False)


def muzzle_flash():
    w = h = 16
    x, y = grid(w, h)
    dx, dy = x - 3, y - 8
    ang = np.arctan2(dy, dx)
    r = np.sqrt(dx * dx + dy * dy)
    reach = 3 + 10 * np.clip(np.cos(ang), 0, 1) ** 3 + 2.5 * (np.cos(ang * 6) > 0.6)
    m = r < reach
    t = np.clip(r / np.maximum(reach, 1e-3), 0, 1)
    idx = np.clip((5 - t * 5.5), 0, 5).astype(int)
    col = FIRE[idx]
    m &= ~((r > 2) & (np.abs(dy) > 5))
    return rgba(col, m, quant=False)


def spark(i):
    w = h = 8
    out = np.zeros((h, w, 3))
    m = np.zeros((h, w), bool)
    if i == 0:
        pts = [(4, 4, 5), (3, 4, 4), (5, 4, 4), (4, 3, 4), (4, 5, 4), (2, 4, 2), (6, 4, 2), (4, 2, 2), (4, 6, 2)]
    elif i == 1:
        pts = [(6, 1, 5), (5, 2, 4), (4, 3, 3), (3, 4, 2), (2, 5, 1), (1, 6, 1)]
    else:
        pts = [(4, 4, 5), (2, 2, 3), (6, 3, 3), (3, 6, 2), (6, 6, 2), (1, 4, 1), (5, 1, 2)]
    for x, y, k in pts:
        out[y, x] = FIRE[k]
        m[y, x] = True
    return rgba(out, m, quant=False)


def fire(i):
    w, h = 32, 48
    x, y = grid(w, h)
    t = i / 8.0
    u = x / w
    v = y / h
    # vertical noise period 4 cells per frame height; scroll exactly one cell per 2 frames
    n1 = vnoise2a(u, (v + t) % 1.0, 6, 4, 400)
    n2 = vnoise2a(u, (v * 2 + 2 * t) % 1.0, 12, 8, 401)
    n = 0.65 * n1 + 0.35 * n2
    base = np.exp(-((u - 0.5) / (0.36 - 0.24 * (1 - v))) ** 2)        # narrower towards the top
    height = smooth(v, 0.05, 0.95)                                    # 0 at top, 1 at bottom
    I = base * (0.25 + 0.95 * height) * (0.55 + 0.9 * n) - 0.12 * (1 - height)
    m = I > 0.42
    idx = np.clip(((I - 0.42) / 0.75) * 6, 0, 5).astype(int)
    col = FIRE[idx]
    return rgba(col, m, quant=False)


def smoke(i):
    w = h = 32
    x, y = grid(w, h)
    rng = np.random.default_rng(420 + i)
    rad = 6 + i * 2.6
    cx, cy = 16, 18 - i * 1.0
    d = np.sqrt((x - cx) ** 2 + ((y - cy) * 1.1) ** 2)
    n = fbm2(x / 32, y / 32, 4, 3, 430 + i, periodic=False)
    a = smooth(rad + (n - 0.5) * 8 - d, 0, 5) * (0.75 - 0.13 * i)
    a = np.round(a * 8) / 8
    g = 70 + 40 * n
    rgb = np.dstack([g * 0.98, g * 0.97, g])
    return soft(rgb, a)


def rain_drop():
    a = np.array([0.15, 0.3, 0.45, 0.6, 0.75, 0.9])[:, None]
    rgb = np.ones((6, 1, 3)) * np.array([186, 194, 200])
    return soft(rgb, a)


def splash(i):
    w, h = 16, 8
    out = np.zeros((h, w, 3))
    m = np.zeros((h, w), bool)
    x, y = grid(w, h)
    rr = 2.5 + i * 2.2
    ring = np.abs(np.sqrt(((x - 8) / 2) ** 2 + (y - 6) ** 2) * 2 - rr) < 0.9
    if i == 2:
        ring &= (ihash(x.astype(int), y.astype(int), seed=7) > 0.4)
    m |= ring
    drops = {0: [(8, 2), (6, 3), (10, 3)], 1: [(4, 2), (12, 2), (8, 1)], 2: [(2, 4), (14, 4)]}[i]
    for dx, dy in drops:
        m[dy, dx] = True
    out[m] = (170, 182, 190)
    return rgba(out, m, quant=False)


def light_radial():
    x, y = grid(256, 256)
    r = np.sqrt((x - 128) ** 2 + (y - 128) ** 2) / 128
    a = np.clip(1 - r, 0, 1) ** 2
    return soft(np.ones((256, 256, 3)) * 255, a)


def light_cone():
    x, y = grid(512, 512)
    dx, dy = x - 256, y - 256
    r = np.sqrt(dx * dx + dy * dy)
    ang = np.abs(np.degrees(np.arctan2(dy, dx)))
    edge = 1 - smooth(ang, 17, 27)                 # ~50 deg opening, soft edges
    rad = np.clip(1 - r / 256, 0, 1) ** 1.4
    a = edge * rad * smooth(r, 0, 6)
    return soft(np.ones((512, 512, 3)) * 255, a)


def shadow_blob():
    x, y = grid(24, 12)
    d = np.sqrt(((x - 12) / 12) ** 2 + ((y - 6) / 6) ** 2)
    a = np.clip(1 - d, 0, 1) ** 0.8 * 0.6
    return soft(np.zeros((12, 24, 3)), a)


def footprint():
    pat = [".XX...",
           "XXX.XX",
           "XXX.XX",
           ".XX..."]
    m = np.array([[c == "X" for c in row] for row in pat])
    col = np.zeros((4, 6, 3)) + (44, 34, 28)
    return rgba(col, m, quant=False)


def build_fx():
    out = []
    for i in range(6):
        out.append(("blood_%d.png" % i, blood(i)))
    for i in range(2):
        out.append(("blood_trail_%d.png" % i, blood_trail(i)))
    out.append(("glass_shards.png", glass_shards()))
    out.append(("bullet_casing.png", bullet_casing()))
    out.append(("muzzle_flash.png", muzzle_flash()))
    for i in range(3):
        out.append(("spark_%d.png" % i, spark(i)))
    for i in range(8):
        out.append(("fire_%d.png" % i, fire(i)))
    for i in range(4):
        out.append(("smoke_%d.png" % i, smoke(i)))
    out.append(("rain_drop.png", rain_drop()))
    for i in range(3):
        out.append(("splash_%d.png" % i, splash(i)))
    out.append(("light_radial.png", light_radial()))
    out.append(("light_cone.png", light_cone()))
    out.append(("shadow_blob.png", shadow_blob()))
    out.append(("footprint.png", footprint()))
    return out


# --------------------------------------------------------------------------
# title background: ruined street at dusk (640 x 360)
# --------------------------------------------------------------------------
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0 - 0.47


def zombie(d, x, base, hgt, col, rng, lean=1):
    """Shambling silhouette, feet at (x, base), facing left (lean=1) or right."""
    s = hgt / 40.0
    f = -lean
    hip = (x, base - 19 * s)
    neck = (x + f * 3 * s, base - 33 * s)
    w = max(2, int(round(3 * s)))
    stride = rng.uniform(3, 7) * s
    d.line([hip, (x - stride, base)], fill=col, width=w)
    d.line([hip, (x + stride * 0.6, base - 1)], fill=col, width=w)
    d.line([(x + stride * 0.6, base - 1), (x + stride * 0.6 + f * 2 * s, base)], fill=col, width=w)
    torso = [(hip[0] - 3 * s, hip[1]), (hip[0] + 3 * s, hip[1]), (neck[0] + 3.5 * s, neck[1]), (neck[0] - 3.5 * s, neck[1] + 1 * s)]
    d.polygon(torso, fill=col)
    head = (neck[0] + f * 1.5 * s + rng.uniform(-1, 1) * s, neck[1] - 4 * s)
    d.ellipse([head[0] - 2.6 * s, head[1] - 3 * s, head[0] + 2.6 * s, head[1] + 3 * s], fill=col)
    sh = (neck[0], neck[1] + 2 * s)
    for k in range(2):
        reach = rng.uniform(9, 13) * s
        drop = rng.uniform(-1, 4) * s
        hand = (sh[0] + f * reach, sh[1] + drop + k * 2 * s)
        elbow = (sh[0] + f * reach * 0.5, sh[1] + drop * 0.5 + 2 * s)
        d.line([sh, elbow, hand], fill=col, width=max(1, w - 1))


def build_menu_bg():
    W, H = 640, 360
    x, y = grid(W, H)
    rng = np.random.default_rng(900)
    horizon = 262
    # sky
    t = np.clip(y / horizon, 0, 1)
    top, mid, low = np.array([30, 28, 44]), np.array([74, 58, 74]), np.array([156, 100, 76])
    sky = np.where((t < 0.6)[..., None], top + (mid - top) * (t / 0.6)[..., None],
                   mid + (low - mid) * ((t - 0.6) / 0.4)[..., None])
    sun = np.array([470, 236])
    ds = np.sqrt((x - sun[0]) ** 2 + ((y - sun[1]) * 1.3) ** 2)
    sky = sky + np.array([90, 50, 20]) * np.exp(-ds / 70)[..., None] * (y < horizon + 20)[..., None]
    disc = ds < 17
    sky = np.where(disc[..., None], np.array([226, 168, 104]), sky)
    # streaky clouds, under-lit
    cn = vnoise2a(x / W, y / H, 6, 40, 901) * 0.6 + vnoise2a(x / W, y / H, 24, 80, 902) * 0.4
    cl = (cn > 0.62) & (y < 200)
    sky = np.where(cl[..., None], sky * 0.72 + np.array([30, 18, 22]), sky)
    rim = cl & ~np.roll(cl, -1, 0) & (y > 80)
    sky = np.where(rim[..., None], sky * 0.8 + np.array([70, 40, 20]), sky)
    img = sky.copy()
    lay = Image.new("L", (W, H), 0)

    def skyline(seed, base, hmin, hmax, wmin, wmax, broken=0.3):
        r = np.random.default_rng(seed)
        im = Image.new("L", (W, H), 0)
        d = ImageDraw.Draw(im)
        xx = -10
        while xx < W:
            bw = int(r.integers(wmin, wmax))
            bh = int(r.integers(hmin, hmax))
            top_ = base - bh
            d.rectangle([xx, top_, xx + bw, base + 60], fill=255)
            if r.random() < broken:                                    # jagged ruined top
                pts = [(xx, top_)]
                for k in range(5):
                    pts.append((xx + bw * (k + 1) / 6, top_ - r.integers(-10, 14)))
                pts.append((xx + bw, top_))
                d.polygon(pts + [(xx + bw, top_ + 2), (xx, top_ + 2)], fill=255)
                d.polygon([(xx + bw * 0.3, top_), (xx + bw * 0.7, top_), (xx + bw * 0.55, top_ + bh * 0.3)], fill=0)
            if r.random() < 0.25:
                d.line([(xx + bw // 2, top_), (xx + bw // 2, top_ - r.integers(8, 20))], fill=255, width=1)
            xx += bw + int(r.integers(0, 6))
        return np.array(im) > 0

    far = skyline(910, horizon, 40, 120, 18, 46, 0.4)
    img = np.where(far[..., None], np.array([70, 56, 72]) * 0.9 + img * 0.12, img)
    # leaning broken tower on the far skyline
    tw = Image.new("L", (W, H), 0)
    ImageDraw.Draw(tw).polygon([(380, horizon), (398, horizon), (414, 120), (404, 112), (396, 118)], fill=255)
    tw = np.array(tw) > 0
    img = np.where(tw[..., None], np.array([62, 50, 66]), img)
    mid_ = skyline(920, horizon + 22, 50, 150, 30, 70, 0.35)
    midc = np.array([40, 34, 46])
    img = np.where(mid_[..., None], midc, img)
    # windows on the mid layer: dark, a few broken frames, two dim fires
    win = mid_ & ((x.astype(int) % 9) < 4) & ((y.astype(int) % 12) < 6) & (y < horizon + 10)
    win &= np.roll(mid_, 4, 1) & np.roll(mid_, -4, 1) & np.roll(mid_, 5, 0)
    wv = ihash((x // 9).astype(int), (y // 12).astype(int), seed=5)
    img = np.where((win & (wv > 0.3))[..., None], np.array([26, 22, 30]), img)
    glow = win & (wv > 0.985) & (x > 300)
    img = np.where(glow[..., None], np.array([150, 80, 34]), img)
    # power poles and sagging wires
    d0 = Image.new("L", (W, H), 0)
    dd = ImageDraw.Draw(d0)
    poles = [250, 410, 600]
    for px in poles:
        dd.line([(px, horizon + 40), (px, 150)], fill=255, width=2)
        dd.line([(px - 10, 158), (px + 10, 158)], fill=255, width=2)
    for a, b in zip(poles[:-1], poles[1:]):
        for off in (-9, 9):
            pts = [(a + off + (b - a) * s, 158 + 22 * np.sin(np.pi * s)) for s in np.linspace(0, 1, 30)]
            dd.line(pts, fill=255, width=1)
    wires = np.array(d0) > 0
    img = np.where(wires[..., None], np.array([30, 26, 34]), img)
    # fog bands
    fog = smooth(y, 200, 268) * (1 - smooth(y, 290, 340))
    fn = vnoise2a(x / W, y / H, 8, 6, 930)
    img = img * (1 - 0.45 * fog * (0.6 + 0.6 * fn))[..., None] + np.array([118, 96, 100]) * (0.45 * fog * (0.6 + 0.6 * fn))[..., None]
    # zombies in the fog (far: pale & small, near: dark & large)
    zl = Image.new("RGB", (W, H), (0, 0, 0))
    zm = Image.new("L", (W, H), 0)
    zr = np.random.default_rng(940)
    crowd = [(296, horizon + 30, 26, 0.62), (334, horizon + 32, 28, 0.58), (508, horizon + 36, 30, 0.5),
             (468, horizon + 52, 44, 0.25), (606, horizon + 70, 58, 0.06), (372, horizon + 48, 40, 0.3),
             (560, horizon + 44, 36, 0.38)]
    zimg = img.copy()
    for zx, zb, zh, fogk in crowd:
        lm = Image.new("L", (W, H), 0)
        zombie(ImageDraw.Draw(lm), zx, zb, zh, 255, zr)
        mm = np.array(lm) > 0
        c = np.array([20, 16, 24]) * (1 - fogk) + np.array([104, 84, 92]) * fogk
        zimg = np.where(mm[..., None], c, zimg)
    img = zimg
    # ground: sidewalk + road
    ground = y > horizon + 40
    road = np.array([46, 42, 46]) * (0.85 + 0.3 * fbm2(x / W, y / H, 16, 3, 950, periodic=False))[..., None]
    img = np.where(ground[..., None], road, img)
    curb = (y > horizon + 40) & (y < horizon + 44)
    img = np.where(curb[..., None], np.array([92, 82, 86]), img)
    crack = (vnoise2a(x / W, y / H, 30, 6, 951) > 0.78) & (y > horizon + 50)
    img = np.where(crack[..., None], img * 0.6, img)
    debris = (ihash(x.astype(int), y.astype(int), seed=952) > 0.992) & (y > horizon + 44)
    img = np.where(debris[..., None], np.array([120, 110, 100]), img)
    # abandoned car (side view, facing left), rim-lit by the low sun
    cm = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cm)
    cb = horizon + 64
    cd.polygon([(290, cb - 6), (292, cb - 22), (318, cb - 26), (340, cb - 44), (398, cb - 44), (418, cb - 26),
                (446, cb - 24), (448, cb - 6)], fill=255)
    car = np.array(cm) > 0
    body = np.array([58, 34, 32]) * (0.8 + 0.35 * fbm2(x / W, y / H, 40, 2, 960, periodic=False))[..., None]
    img = np.where(car[..., None], body, img)
    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon([(344, cb - 40), (366, cb - 40), (366, cb - 28), (326, cb - 27)], fill=255)
    wd.polygon([(372, cb - 40), (396, cb - 40), (412, cb - 27), (372, cb - 28)], fill=255)
    wn = np.array(wm) > 0
    img = np.where(wn[..., None], np.array([22, 20, 26]), img)
    shards = wn & (ihash(x.astype(int), y.astype(int), seed=961) > 0.9) & ((y % 3) < 1)
    img = np.where(shards[..., None], np.array([120, 110, 120]), img)
    edge = car & ~np.roll(car, 1, 0)
    img = np.where(edge[..., None], np.array([170, 104, 70]), img)
    redge = car & ~np.roll(car, -1, 1)
    img = np.where(redge[..., None], np.array([140, 84, 60]), img)
    for wx, flat in ((322, False), (418, True)):
        ww = Image.new("L", (W, H), 0)
        ImageDraw.Draw(ww).ellipse([wx - 11, cb - 14 + (3 if flat else 0), wx + 11, cb + 4], fill=255)
        wh = np.array(ww) > 0
        img = np.where(wh[..., None], np.array([18, 16, 18]), img)
        hub = (np.abs(x - wx) < 3) & (np.abs(y - (cb - 5)) < 3)
        img = np.where(hub[..., None], np.array([70, 64, 66]), img)
    # street lamp with a warm, flickering light cone
    lp = Image.new("L", (W, H), 0)
    ld = ImageDraw.Draw(lp)
    ld.line([(560, cb + 4), (560, 140)], fill=255, width=3)
    ld.line([(560, 142), (528, 146)], fill=255, width=2)
    ld.rectangle([516, 144, 534, 150], fill=255)
    lamp = np.array(lp) > 0
    dx, dy = x - 525, y - 152
    cone = (dy > 0) & (np.abs(dx) < dy * 0.55 + 4)
    li = np.where(cone, np.exp(-dy / 140.0) * smooth(dy * 0.55 + 4 - np.abs(dx), 0, 14), 0) * 0.5
    halo = np.exp(-np.sqrt(dx ** 2 + (dy * 1.4) ** 2) / 22.0) * 0.9
    light = np.clip(li + halo, 0, 1)
    img = img + np.array([150, 112, 60]) * light[..., None]
    img = np.where(lamp[..., None], np.array([26, 24, 28]), img)
    bulb = (np.abs(x - 525) < 7) & (y > 150) & (y < 153)
    img = np.where(bulb[..., None], np.array([255, 226, 150]), img)
    pool = (y > cb - 2) & (np.abs(x - 525) < 70) & (((x - 525) / 70) ** 2 + ((y - cb - 18) / 16) ** 2 < 1)
    img = img + np.array([60, 42, 20]) * pool[..., None] * 0.6
    # foreground rubble on the left, then darken the left 40% for the menu
    rb = Image.new("L", (W, H), 0)
    rd = ImageDraw.Draw(rb)
    rr = np.random.default_rng(970)
    for k in range(26):
        bx, by = rr.uniform(0, 300), rr.uniform(H - 40, H + 6)
        s = rr.uniform(6, 22)
        rd.polygon([(bx, by), (bx + s, by - s * 0.6), (bx + s * 1.6, by + 2), (bx + s * 0.4, by + 6)], fill=255)
    rub = np.array(rb) > 0
    img = np.where(rub[..., None], np.array([30, 26, 30]) * (0.8 + 0.4 * fbm2(x / W, y / H, 30, 2, 971, periodic=False))[..., None], img)
    dark = 0.38 + 0.62 * smooth(x, 0, 0.4 * W + 60)
    img = img * dark[..., None]
    vig = 1 - 0.35 * smooth(np.sqrt(((x - 400) / 420) ** 2 + ((y - 200) / 260) ** 2), 0.6, 1.2)
    img = img * vig[..., None]
    # ordered dither then palette-quantise (pixel-art banding)
    img = img + BAYER[(y.astype(int) % 4), (x.astype(int) % 4)][..., None] * 10
    out = np.zeros((H, W, 4), np.uint8)
    out[..., :3] = quantize(img)
    out[..., 3] = 255
    return out
