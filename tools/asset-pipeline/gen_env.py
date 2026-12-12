#!/usr/bin/env python3
"""DEAD CITY - environment art generator.

Generates every environment sprite defined in docs/game/asset-contract.md
section 2 (floors, walls, roofs, props, vehicles, fx, menu background) from
code: procedural per-pixel floor textures and a voxel renderer using the
contract projection. Deterministic (fixed seeds).

    python3 tools/asset-pipeline/gen_env.py            # build everything + checks
    python3 tools/asset-pipeline/gen_env.py --only floors,walls
    python3 tools/asset-pipeline/gen_env.py --preview [path]   # test scene
"""
import argparse
import json
import os
import sys
import time

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ENV = os.path.join(ROOT, "assets", "sprites", "env")
FX = os.path.join(ROOT, "assets", "sprites", "fx")
UI = os.path.join(ROOT, "assets", "sprites", "ui")
DEFAULT_PREVIEW = "/tmp/claude-0/s/405051892461/scratchpad/env_preview.png"


def save_png(arr, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    Image.fromarray(np.ascontiguousarray(arr), "RGBA").save(path, optimize=True)


def save_json(obj, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(obj, f, indent=1, sort_keys=False)
        f.write("\n")


# Texels between packed HD sprites: room for mipmaps (level 2 still has 2 px).
PACK_PAD = 8


def _logical(vals):
    """HD texel values -> logical px (the packer keeps them on the grid)."""
    from env_kit import HD
    out = []
    for v in vals:
        assert int(v) % HD == 0, "HD value %s is off the logical grid" % (vals,)
        out.append(int(v) // HD)
    return out


def grid_atlas(frames, fw, fh, cols):
    rows = (len(frames) + cols - 1) // cols
    atlas = np.zeros((rows * fh, cols * fw, 4), np.uint8)
    index = {}
    for i, (name, img) in enumerate(frames):
        assert img.shape[:2] == (fh, fw), (name, img.shape)
        r, c = divmod(i, cols)
        atlas[r * fh:(r + 1) * fh, c * fw:(c + 1) * fw] = img
        index[name] = i
    return atlas, index


# --------------------------------------------------------------------------
def _tile_meta(env_floors, idx):
    """Grid metadata of a floor/roof atlas, in logical px. `diamond` is the
    64x32 tile's box inside a frame (the rest is the mipmap margin)."""
    g = env_floors.GUT
    return {"frame_size": [env_floors.FW, env_floors.FH], "columns": 8,
            "diamond": [g, g, env_floors.TW, env_floors.TH], "frames": idx}


def build_floors():
    import env_floors
    from env_kit import HD
    frames = env_floors.build_floors()
    atlas, idx = grid_atlas(frames, env_floors.FW * HD, env_floors.FH * HD, 8)
    save_png(atlas, os.path.join(ENV, "floors.png"))
    save_json(_tile_meta(env_floors, idx), os.path.join(ENV, "floors.json"))
    return atlas.shape


def build_roofs():
    import env_floors
    from env_kit import HD
    frames = env_floors.build_roofs()
    atlas, idx = grid_atlas(frames, env_floors.FW * HD, env_floors.FH * HD, 8)
    save_png(atlas, os.path.join(ENV, "roofs.png"))
    save_json(_tile_meta(env_floors, idx), os.path.join(ENV, "roofs.json"))
    return atlas.shape


def build_walls():
    import env_walls
    from env_kit import HD
    frames = env_walls.build_walls()
    cols = 16
    atlas, idx = grid_atlas(frames, 80 * HD, 112 * HD, cols)
    save_png(atlas, os.path.join(ENV, "walls.png"))
    save_json({"frame_size": [80, 112], "anchor": [40, 92], "columns": cols, "frames": idx},
              os.path.join(ENV, "walls.json"))
    return atlas.shape


def build_props():
    import env_props
    import env_props_v3  # noqa: F401  registers the v0.3 props after the originals
    import env_props_v4  # noqa: F401  v0.4 gathering props (stump, boulder) after v0.3
    import env_props_v5  # noqa: F401  v0.5 stairs after v0.4
    import env_props_v7  # noqa: F401  v0.7.3 clothing store furniture after v0.5
    import env_props_v8  # noqa: F401  v0.9 favela, street, metro and Carnaval props after v0.7.3
    import env_props_v9  # noqa: F401  v0.9 beach, feira, padaria, boteco and cart props after v8
    import env_props_br_items  # noqa: F401  v0.9 Brazilian items (hammock) after v9
    from env_kit import HD, pack
    items, meta = env_props.build_props()
    placement, pages = pack(items, 2048 * HD, PACK_PAD)
    props = {}
    for name, info in meta.items():
        fr = []
        for k, (anchor, foot, shape) in enumerate(info["frames"]):
            p, x, y = placement[(name, k)]
            fr.append({"page": p, "rect": _logical([x, y, shape[1], shape[0]]),
                       "anchor": _logical(anchor), "foot": [int(foot[0]), int(foot[1])]})
        props[name] = {"rotations": info["rotations"], "frames": fr}
    for f in os.listdir(ENV) if os.path.isdir(ENV) else []:
        if f.startswith("props_") and f.endswith(".png"):
            os.remove(os.path.join(ENV, f))
    names = []
    for i, pg in enumerate(pages):
        save_png(pg, os.path.join(ENV, "props_%d.png" % i))
        names.append("props_%d.png" % i)
    save_json({"pages": names, "props": props}, os.path.join(ENV, "props.json"))
    return [p.shape for p in pages]


def save_png_if_changed(arr, path):
    """Write the page only when its pixels changed (no binary churn on the
    pages of the original vehicles when new models are added)."""
    if os.path.exists(path):
        old = np.asarray(Image.open(path).convert("RGBA"))
        if old.shape == arr.shape and np.array_equal(old, arr):
            return False
    save_png(arr, path)
    return True


def build_vehicles():
    """Pack each vehicle group into its own pages: the original models into
    vehicles*.png exactly as before, the Brazilian ones (v0.9,
    env_vehicles_br.GROUP) into vehicles_br*.png after them."""
    import env_vehicles
    import env_vehicles_br
    from env_kit import HD, pack
    groups = {}
    for name in env_vehicles.MODELS:
        groups.setdefault(env_vehicles_br.GROUP.get(name, ""), []).append(name)
    models, names, shapes = {}, [], []
    for grp, members in groups.items():
        items, meta = env_vehicles_br.build_group(members)
        placement, pages = pack(items, 2048 * HD, PACK_PAD)
        base = len(names)
        stem = "vehicles" if not grp else "vehicles_" + grp
        for i, pg in enumerate(pages):
            n = stem + ".png" if i == 0 else "%s_%d.png" % (stem, i)
            save_png_if_changed(pg, os.path.join(ENV, n))
            names.append(n)
            shapes.append(pg.shape)
        for name in members:
            info = meta[name]
            fr = []
            for k, (anchor, shape) in enumerate(info["frames"]):
                p, x, y = placement[(name, k)]
                fr.append({"page": base + p, "rect": _logical([x, y, shape[1], shape[0]]),
                           "anchor": _logical(anchor)})
            models[name] = {"length": info["length"], "width": info["width"], "frames": fr}
        del items, pages
    save_json({"models": models, "pages": names}, os.path.join(ENV, "vehicles.json"))
    return shapes


def build_fx():
    import env_fx
    out = env_fx.build_fx()
    for name, img in out:
        save_png(img, os.path.join(FX, name))
    save_png(env_fx.build_menu_bg(), os.path.join(UI, "menu_bg.png"))
    return len(out)


STEPS = [("floors", build_floors), ("walls", build_walls), ("roofs", build_roofs),
         ("props", build_props), ("vehicles", build_vehicles), ("fx", build_fx)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--preview", nargs="?", const=DEFAULT_PREVIEW, default=None)
    ap.add_argument("--no-check", action="store_true")
    a = ap.parse_args()
    only = [s for s in a.only.split(",") if s]
    if a.preview and not only:
        import env_checks
        env_checks.preview(a.preview)
        return
    for name, fn in STEPS:
        if only and name not in only:
            continue
        t = time.time()
        res = fn()
        print("%-9s %-40s %.1fs" % (name, res, time.time() - t))
    if not a.no_check:
        import env_checks
        ok = env_checks.run_all(only)
        if not ok:
            sys.exit(1)
    if a.preview:
        import env_checks
        env_checks.preview(a.preview)


if __name__ == "__main__":
    main()
