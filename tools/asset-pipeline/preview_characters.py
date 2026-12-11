#!/usr/bin/env python3
"""Preview compositor for the character sheets made by gen_characters.py.

Mimics what the engine shader does with the contract encoding (asset-contract
3.2): part = (G - 8) / 16 selects a palette slot, colour = slot * R/255 * 1.08.
The zombie palette paints blood where B < 70 and shows skin through torn cloth
where B > 205. Overlays are tinted (modulate) and drawn over the body; the
weapon is placed with its grip pixel on the hand grip from characters.json,
rotated by the hand angle, behind the body when behind == 1.

The sheets are HD (assets/sprites/hd.json); this preview works on the
logical grid, so it keeps one texel of each HD x HD block. They are packed
(characters.json "layers": each frame cropped to its picture and placed at
[x, y, w, h, ox, oy]); the preview puts every crop back into its frame cell.

Usage: python3 tools/asset-pipeline/preview_characters.py OUT.png [--scale 4]
       [--extra OUT2.png]   (extra = remaining anims + all overlays)
"""
from __future__ import annotations

import argparse
import json
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CHAR_DIR = os.path.join(ROOT, "assets", "sprites", "characters")
WPN_DIR = os.path.join(ROOT, "assets", "sprites", "weapons")
HD = int(json.load(open(os.path.join(ROOT, "assets", "sprites", "hd.json")))["scale"])


def _open_logical(path):
    """The sheet at one texel per logical pixel (nearest: part ids stay exact)."""
    return np.array(Image.open(path).convert("RGBA"))[::HD, ::HD]

SURVIVOR = {1: (198, 152, 120), 2: (58, 36, 32), 3: (92, 102, 74), 4: (92, 102, 74), 5: (198, 152, 120),
            6: (198, 152, 120), 7: (70, 82, 104), 8: (70, 82, 104), 9: (70, 82, 104), 10: (84, 66, 50),
            11: (26, 22, 20)}
SURVIVOR_B = {1: (150, 104, 80), 2: (40, 26, 22), 3: (120, 64, 52), 4: (150, 104, 80), 5: (150, 104, 80),
              6: (150, 104, 80), 7: (88, 78, 64), 8: (88, 78, 64), 9: (88, 78, 64), 10: (40, 36, 34),
              11: (26, 22, 20)}
ZOMBIE = {1: (132, 146, 116), 2: (70, 22, 22), 3: (104, 96, 82), 4: (104, 96, 82), 5: (132, 146, 116),
          6: (132, 146, 116), 7: (66, 70, 80), 8: (66, 70, 80), 9: (66, 70, 80), 10: (56, 50, 44),
          11: (22, 22, 20)}
BG = (50, 54, 48)
BG2 = (56, 60, 53)


def swap(tile, pal, zombie=False):
    a = tile[..., 3] > 0
    part = tile[..., 1].astype(int) // 16          # G = part * 16 + u (contract 3.2)
    shade = tile[..., 0].astype(float) / 255.0 * 1.08
    out = np.zeros(tile.shape[:2] + (4,), dtype=np.uint8)
    rgb = np.zeros(tile.shape[:2] + (3,))
    for pid, col in pal.items():
        rgb[part == pid] = col
    if zombie:
        b = (tile[..., 2].astype(int) & 15) * 17      # B = v * 16 + noise
        cloth = np.isin(part, (3, 4, 7, 8, 9))
        rgb[cloth & (b > 205)] = pal[1]
        rgb[(b < 70) & (part != 11) & (part != 2)] = (96, 20, 18)
    lit = rgb * shade[..., None]
    lit[part == 11] = rgb[part == 11]
    out[..., :3] = np.clip(lit, 0, 255).astype(np.uint8)
    out[..., 3] = np.where(a, 255, 0)
    return Image.fromarray(out, "RGBA")


def tint(tile, col):
    g = tile[..., 0].astype(float) / 255.0 * 1.1
    out = np.zeros_like(tile)
    for c in range(3):
        out[..., c] = np.clip(g * col[c], 0, 255).astype(np.uint8)
    out[..., 3] = tile[..., 3]
    return Image.fromarray(out, "RGBA")


def weapon_layer(size, anchor, hand, wimg, grip):
    """Return an RGBA layer with the weapon rotated about its grip."""
    hx, hy, ang, _b = hand
    w = wimg
    gx, gy = grip
    if 90 < ang < 270:
        w = w.transpose(Image.FLIP_TOP_BOTTOM)
        gy = w.height - 1 - gy
    R = int(max(w.width, w.height) * 1.5) + 4
    pad = Image.new("RGBA", (2 * R + 1, 2 * R + 1))
    pad.paste(w, (R - gx, R - gy))
    rotd = pad.rotate(-ang, resample=Image.NEAREST, center=(R + 0.5, R + 0.5))
    layer = Image.new("RGBA", size)
    layer.paste(rotd, (int(round(anchor[0] + hx - R)), int(round(anchor[1] + hy - R))), rotd)
    return layer


class Sheets:
    def __init__(self):
        self.meta = json.load(open(os.path.join(CHAR_DIR, "characters.json")))
        self.stand = _open_logical(os.path.join(CHAR_DIR, "body_stand.png"))
        self.ground = _open_logical(os.path.join(CHAR_DIR, "body_ground.png"))
        self.ov = {}
        for f in os.listdir(CHAR_DIR):
            if f.endswith(".png") and not f.startswith("body_"):
                self.ov[f[:-4]] = _open_logical(os.path.join(CHAR_DIR, f))
        self.wmeta = json.load(open(os.path.join(WPN_DIR, "weapons.json")))
        self.wimg = {k: Image.fromarray(_open_logical(os.path.join(WPN_DIR, k + ".png"))) for k in self.wmeta}

    def tile(self, key, sheet, kind, d, col):
        """Frame (d, col) of layer [key] as a whole logical frame cell."""
        m = self.meta[kind]
        fw, fh = m["frame"]
        layer = self.meta.get("layers", {}).get(key)
        if layer is None:  # an unpacked grid sheet
            return sheet[d * fh:(d + 1) * fh, col * fw:(col + 1) * fw]
        x, y, w, h, ox, oy = layer["frames"][d * int(m["cols"]) + col]
        out = np.zeros((fh, fw, 4), dtype=sheet.dtype)
        out[oy:oy + h, ox:ox + w] = sheet[y:y + h, x:x + w]
        return out

    def cell(self, kind, anim, d, i, pal, zombie=False, overlays=(), weapon=None, bgi=0):
        m = self.meta[kind]
        fw, fh = m["frame"]
        col = m["anims"][anim]["start"] + i
        sheet = self.stand if kind == "stand" else self.ground
        tile = self.tile("body_" + kind, sheet, kind, d, col)
        img = Image.new("RGBA", (fw, fh), BG if bgi % 2 == 0 else BG2)
        ax, ay = m["anchor"]
        img.putpixel((ax, ay), (80, 86, 76, 255))
        wl = None
        hand = None
        if weapon and kind == "stand":
            hand = self.meta["hand"][anim][d][i]
            wl = weapon_layer((fw, fh), (ax, ay), hand, self.wimg[weapon], self.wmeta[weapon]["grip"])
            if hand[3]:
                img.alpha_composite(wl)
        img.alpha_composite(swap(tile, pal, zombie))
        for name, tcol in overlays:
            key = f"{name}_{kind}"
            if key in self.ov:
                img.alpha_composite(tint(self.tile(key, self.ov[key], kind, d, col), tcol))
        if wl is not None and not hand[3]:
            img.alpha_composite(wl)
        return img


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--scale", type=int, default=4)
    ap.add_argument("--extra", default=None)
    args = ap.parse_args()
    S = Sheets()
    hair = [("hair_short", (66, 48, 34))]
    zhair = [("hair_long", (60, 56, 48))]

    # ---- main preview: idle/walk/attack (survivor + bat), zwalk (zombie); ground fall/crawl
    stand_seq = [("idle", 1, SURVIVOR, False, hair, "bat"), ("walk", 6, SURVIVOR, False, hair, "bat"),
                 ("attack", 4, SURVIVOR, False, hair, "bat"), ("zwalk", 6, ZOMBIE, True, zhair, None)]
    sw, sh = S.meta["stand"]["frame"]
    gw, gh = S.meta["ground"]["frame"]
    ncol = sum(c for _, c, *_ in stand_seq)
    W = max(ncol * sw, 8 * gw)
    canvas = Image.new("RGBA", (W, 8 * sh + 8 * gh), (30, 32, 30, 255))
    for d in range(8):
        x = 0
        for anim, cnt, pal, z, ov, wpn in stand_seq:
            for i in range(cnt):
                canvas.alpha_composite(S.cell("stand", anim, d, i, pal, z, ov, wpn, bgi=x // sw + d), (x, d * sh))
                x += sw
        x = 0
        for anim, pal, z, ov in (("fall", SURVIVOR, False, hair), ("crawl", ZOMBIE, True, zhair)):
            for i in range(4):
                canvas.alpha_composite(S.cell("ground", anim, d, i, pal, z, ov, bgi=x // gw + d), (x, 8 * sh + d * gh))
                x += gw
    canvas = canvas.resize((canvas.width * args.scale, canvas.height * args.scale), Image.NEAREST)
    canvas.convert("RGB").save(args.out)

    if args.extra:
        seq = [("sneak", 4, SURVIVOR_B, False, [("hair_curly", (40, 30, 24)), ("beard", (40, 30, 24))], "knife"),
               ("aim", 2, SURVIVOR, False, [("cap", (70, 74, 56)), ("backpack", (86, 80, 60))], "rifle"),
               ("reload", 2, SURVIVOR, False, [("hair_buzz", (50, 40, 30))], "pistol"),
               ("push", 3, SURVIVOR_B, False, [("hair_long", (120, 92, 60))], "pipe"),
               ("hit", 2, SURVIVOR, False, [("hair_short", (66, 48, 34)), ("backpack", (86, 80, 60))], "axe"),
               ("dodge", 2, SURVIVOR, False, [("cap", (110, 40, 34))], "machete"),
               ("zattack", 4, ZOMBIE, True, [("hair_short", (60, 56, 48))], None)]
        ncol = sum(c for _, c, *_ in seq)
        ex = Image.new("RGBA", (ncol * sw, 8 * sh + 120), (30, 32, 30, 255))
        for d in range(8):
            x = 0
            for anim, cnt, pal, z, ov, wpn in seq:
                for i in range(cnt):
                    ex.alpha_composite(S.cell("stand", anim, d, i, pal, z, ov, wpn, bgi=x // sw + d), (x, d * sh))
                    x += sw
        x = 4
        for name in S.wmeta:
            w = S.wimg[name]
            if x + w.width > ex.width:
                break
            ex.alpha_composite(w, (x, 8 * sh + 8))
            x += w.width + 4
        ex = ex.resize((ex.width * args.scale, ex.height * args.scale), Image.NEAREST)
        ex.convert("RGB").save(args.extra)


if __name__ == "__main__":
    main()
