#!/usr/bin/env python3
"""Cuts the recorded shots into the DEAD CITY trailer.

Reads tools/trailer/edit.json, takes each clip from the shot's recording
(tools/trailer/record.sh writes <shot>.avi and <shot>.json with the frame
the shot rolls at), lays the PT-BR captions over it (a clip may play faster with "speed",
up to 2.0), adds the title cards,
mixes the game's own sound with the score from make_music.py and writes an
H.264/AAC MP4 at 1920x1080, 30 fps.

Usage:
    python3 tools/trailer/build_trailer.py --raw RAW_DIR --out trailer.mp4 [--work DIR]
"""
from __future__ import annotations

import argparse
import json
import subprocess
import wave
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
W, H, FPS, SR = 1920, 1080, 30, 48000
RED = (176, 42, 36, 255)
WHITE = (236, 232, 224, 255)
DIM = (170, 166, 160, 255)


def run(cmd: list[str]) -> None:
    subprocess.run(cmd, check=True)


def font(path: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(path, size)


def spaced(draw: ImageDraw.ImageDraw, xy: tuple[float, float], text: str, f: ImageFont.FreeTypeFont,
           fill: tuple, spacing: float, anchor_center: bool = True) -> float:
    """Draws letter-spaced text centred on xy; returns its width."""
    widths = [draw.textlength(ch, font=f) for ch in text]
    total = sum(widths) + spacing * (len(text) - 1)
    x = xy[0] - total / 2 if anchor_center else xy[0]
    for ch, w in zip(text, widths):
        draw.text((x, xy[1]), ch, font=f, fill=fill, anchor="ls")
        x += w + spacing
    return total


def caption_png(text: str, fonts: dict, out: Path, style: str = "line") -> None:
    """Transparent 1920x1080 overlay: a caption low on the screen with a
    dark band behind it, or a big centred word for montage beats."""
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if style == "beat":
        f = font(fonts["black"], 118)
        band = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        bd = ImageDraw.Draw(band)
        bd.rectangle((0, H // 2 - 110, W, H // 2 + 70), fill=(0, 0, 0, 120))
        img = Image.alpha_composite(img, band)
        d = ImageDraw.Draw(img)
        w = spaced(d, (W / 2, H / 2 + 40), text, f, WHITE, 14)
        d.rectangle((W / 2 - w / 2, H / 2 + 58, W / 2 - w / 2 + 120, H / 2 + 64), fill=RED)
    else:
        f = font(fonts["bold"], 52)
        band = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        bd = ImageDraw.Draw(band)
        for i in range(160):
            a = int(150 * (i / 160))
            bd.line((0, H - 160 + i, W, H - 160 + i), fill=(0, 0, 0, a))
        img = Image.alpha_composite(img, band)
        d = ImageDraw.Draw(img)
        spaced(d, (W / 2, H - 92), text, f, WHITE, 6)
    img.save(out)


def card_png(clip: dict, fonts: dict, out: Path) -> None:
    img = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    if clip["card"] == "title":
        f1 = font(fonts["black"], 210)
        f2 = font(fonts["bold"], 58)
        w = spaced(d, (W / 2, H / 2 + 30), clip["text"], f1, WHITE, 22)
        d.rectangle((W / 2 - w / 2, H / 2 + 62, W / 2 + w / 2, H / 2 + 72), fill=RED)
        spaced(d, (W / 2, H / 2 + 168), clip.get("sub", ""), f2, DIM, 18)
    else:
        f1 = font(fonts["bold"], 54)
        f2 = font(fonts["regular"], 34)
        spaced(d, (W / 2, H / 2 - 10), clip["text"], f1, WHITE, 8)
        spaced(d, (W / 2, H / 2 + 70), clip.get("sub", ""), f2, DIM, 3)
    img.save(out)


def read_wav(p: Path) -> np.ndarray:
    with wave.open(str(p), "rb") as w:
        n = w.getnframes()
        ch = w.getnchannels()
        data = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float32) / 32768.0
    data = data.reshape(-1, ch)
    if ch == 1:
        data = np.repeat(data, 2, axis=1)
    return data


def write_wav(p: Path, data: np.ndarray) -> None:
    pcm = (np.clip(data, -1, 1) * 32767).astype(np.int16)
    with wave.open(str(p), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--raw", required=True, help="folder with <shot>.avi/.json from record.sh")
    ap.add_argument("--out", required=True)
    ap.add_argument("--work", default="")
    ap.add_argument("--edit", default=str(HERE / "edit.json"))
    args = ap.parse_args()
    edit = json.load(open(args.edit, encoding="utf-8"))
    raw = Path(args.raw)
    work = Path(args.work) if args.work else raw / "work"
    work.mkdir(parents=True, exist_ok=True)
    fonts = edit["fonts"]
    segs: list[Path] = []
    audio: list[np.ndarray] = []
    for i, c in enumerate(edit["clips"]):
        dur = float(c["dur"])
        seg = work / f"seg_{i:02d}.mp4"
        wav = work / f"seg_{i:02d}.wav"
        n = int(round(dur * SR))
        if c.get("card"):
            png = work / f"card_{i:02d}.png"
            card_png(c, fonts, png)
            vf = f"fade=t=in:st=0:d={c.get('fade_in', 0.4)},fade=t=out:st={dur - float(c.get('fade_out', 0.5)):.3f}:d={c.get('fade_out', 0.5)}"
            run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-framerate", str(FPS), "-i", str(png), "-t", f"{dur:.3f}",
                 "-vf", vf + ",format=yuv420p", "-c:v", "libx264", "-preset", "medium", "-crf", "14", "-r", str(FPS), str(seg)])
            audio.append(np.zeros((n, 2), dtype=np.float32))
        else:
            meta = json.load(open(raw / f"{c['shot']}.json"))
            ss = meta["start"] / FPS + float(c.get("in", 0.0))
            speed = float(c.get("speed", 1.0))
            src = dur * speed
            inputs = ["-ss", f"{ss:.3f}", "-t", f"{src:.3f}", "-i", str(raw / f"{c['shot']}.avi")]
            chain = f"[0:v]setpts=(PTS-STARTPTS)/{speed},scale={W}:{H}:flags=neighbor,fps={FPS}"
            if c.get("fade_in"):
                chain += f",fade=t=in:st=0:d={c['fade_in']}"
            if c.get("fade_out"):
                chain += f",fade=t=out:st={dur - float(c['fade_out']):.3f}:d={c['fade_out']}"
            chain += "[v0]"
            last = "v0"
            if c.get("text"):
                png = work / f"text_{i:02d}.png"
                caption_png(c["text"], fonts, png, c.get("style", "line"))
                inputs += ["-loop", "1", "-framerate", str(FPS), "-t", f"{dur:.3f}", "-i", str(png)]
                tin = float(c.get("text_at", 0.15))
                tout = min(dur - 0.35, tin + float(c.get("text_for", dur)))
                chain += (f";[1:v]format=rgba,fade=t=in:st={tin:.3f}:d=0.25:alpha=1,"
                          f"fade=t=out:st={tout:.3f}:d=0.3:alpha=1[t];[v0][t]overlay=0:0:shortest=1[v1]")
                last = "v1"
            run(["ffmpeg", "-v", "error", "-y", *inputs, "-filter_complex", chain, "-map", f"[{last}]",
                 "-t", f"{dur:.3f}", "-c:v", "libx264", "-preset", "medium", "-crf", "14", "-pix_fmt", "yuv420p",
                 "-r", str(FPS), str(seg)])
            tempo = ["-af", f"atempo={speed}"] if speed != 1.0 else []
            run(["ffmpeg", "-v", "error", "-y", "-ss", f"{ss:.3f}", "-t", f"{src:.3f}", "-i", str(raw / f"{c['shot']}.avi"),
                 "-vn", *tempo, "-ac", "2", "-ar", str(SR), "-c:a", "pcm_s16le", str(wav)])
            a = read_wav(wav)[:n]
            if len(a) < n:
                a = np.concatenate([a, np.zeros((n - len(a), 2), dtype=np.float32)])
            ramp = min(int(0.04 * SR), n // 2)
            a[:ramp] *= np.linspace(0, 1, ramp)[:, None]
            a[-ramp:] *= np.linspace(1, 0, ramp)[:, None]
            audio.append(a * float(c.get("sfx_gain", 1.0)))
        segs.append(seg)
        print(f"clip {i:02d} {c.get('shot') or c.get('card')} {dur:.1f}s")
    lst = work / "segments.txt"
    lst.write_text("".join(f"file '{p.resolve()}'\n" for p in segs), encoding="utf-8")
    video = work / "video.mp4"
    run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", str(lst), "-c", "copy", str(video)])
    sfx = np.concatenate(audio)
    score_p = work / "score.wav"
    run(["python3", str(HERE / "make_music.py"), "--edit", args.edit, "--out", str(score_p)])
    score = read_wav(score_p)[: len(sfx)]
    if len(score) < len(sfx):
        score = np.concatenate([score, np.zeros((len(sfx) - len(score), 2), dtype=np.float32)])
    mix_cfg = edit["mix"]
    mix = sfx * float(mix_cfg["sfx"]) + score * float(mix_cfg["music"])
    mix /= max(1e-6, float(np.max(np.abs(mix)))) / 0.95
    mix_p = work / "mix.wav"
    write_wav(mix_p, mix)
    run(["ffmpeg", "-v", "error", "-y", "-i", str(video), "-i", str(mix_p), "-map", "0:v", "-map", "1:a",
         "-c:v", "libx264", "-preset", "slow", "-crf", "19", "-pix_fmt", "yuv420p", "-af", "loudnorm=I=-14:TP=-1.5:LRA=11", "-ar", str(SR), "-c:a", "aac", "-b:a", "256k",
         "-movflags", "+faststart", "-shortest", args.out])
    print("trailer:", args.out)


if __name__ == "__main__":
    main()
