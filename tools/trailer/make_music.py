#!/usr/bin/env python3
"""Synthesizes the trailer score for DEAD CITY, timed to the edit.

Original music made from scratch here (no samples): a low drone and a
ticking pulse for the opening, a driving kick/bass pattern for the montage
with an impact on each cut, a riser into silence, and a final "braam" hit
under the title.

Cue times come from tools/trailer/edit.json (clip "cue" and "hit" keys).

Usage:
    python3 tools/trailer/make_music.py --edit tools/trailer/edit.json --out score.wav
"""
from __future__ import annotations

import argparse
import json
import wave

import numpy as np

SR = 48000


def env(n: int, a: float, d: float) -> np.ndarray:
    """Attack/decay envelope over n samples (a, d in seconds)."""
    t = np.arange(n) / SR
    e = np.minimum(t / max(a, 1e-4), 1.0) * np.exp(-np.maximum(t - a, 0) / max(d, 1e-4))
    return e


def add(buf: np.ndarray, sig: np.ndarray, at: float, gain: float = 1.0) -> None:
    i = int(at * SR)
    if i >= len(buf):
        return
    j = min(len(buf), i + len(sig))
    buf[i:j] += sig[: j - i] * gain


def lowpass_fast(x: np.ndarray, cutoff: float) -> np.ndarray:
    """One-pole low-pass via FFT-free block recursion (vectorized chunks)."""
    k = max(1, int(SR / (2 * np.pi * cutoff)))
    kernel = np.exp(-np.arange(k * 6) / k)
    kernel /= kernel.sum()
    return np.convolve(x, kernel)[: len(x)]


def kick(rng: np.random.Generator) -> np.ndarray:
    n = int(0.45 * SR)
    t = np.arange(n) / SR
    f = 42 + 90 * np.exp(-t * 28)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * np.exp(-t * 7)
    click = rng.standard_normal(n) * np.exp(-t * 300) * 0.25
    return np.tanh((body + click) * 2.2)


def impact(rng: np.random.Generator, size: float = 1.0) -> np.ndarray:
    """Cinematic hit: sub drop, noise burst and a metallic ring."""
    n = int(2.8 * SR)
    t = np.arange(n) / SR
    sub = np.sin(2 * np.pi * np.cumsum(36 + 60 * np.exp(-t * 9)) / SR) * np.exp(-t * 1.6)
    noise = lowpass_fast(rng.standard_normal(n), 900) * np.exp(-t * 6) * 3.0
    ring = sum(np.sin(2 * np.pi * f * t + rng.random() * 6) for f in (311.0, 467.0, 733.0, 1021.0))
    ring = ring * np.exp(-t * 3.5) * 0.05
    return np.tanh((sub * 1.4 + noise + ring) * 1.6) * size


def braam(dur: float, root: float = 43.65) -> np.ndarray:
    """Low brass-like swell: stacked detuned saws through a closing filter."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    for mult, g in ((1, 1.0), (1.5, 0.5), (2, 0.6), (3, 0.25)):
        for det in (-0.6, 0.0, 0.7):
            f = root * mult + det
            sig += g * (2 * ((f * t) % 1.0) - 1)
    sig = lowpass_fast(sig / 6, 520)
    e = np.minimum(t / 0.06, 1.0) * np.exp(-t / (dur * 0.45))
    return np.tanh(sig * 2.5) * e


def drone(dur: float, root: float = 55.0) -> np.ndarray:
    n = int(dur * SR)
    t = np.arange(n) / SR
    lfo = 0.5 + 0.5 * np.sin(2 * np.pi * 0.11 * t)
    sig = (np.sin(2 * np.pi * root * t) + 0.5 * np.sin(2 * np.pi * root * 1.498 * t + 1.0)
           + 0.3 * np.sin(2 * np.pi * root * 2.003 * t) * lfo)
    return sig * 0.35


def tick(rng: np.random.Generator) -> np.ndarray:
    n = int(0.05 * SR)
    t = np.arange(n) / SR
    return rng.standard_normal(n) * np.exp(-t * 180) * 0.35


def riser(dur: float, rng: np.random.Generator) -> np.ndarray:
    n = int(dur * SR)
    t = np.arange(n) / SR
    k = t / dur
    f = 80 + 900 * k ** 2
    tone = np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.25
    noise = rng.standard_normal(n) * 0.25
    noise = noise - lowpass_fast(noise, 200 + 3000 * 0.5)
    return (tone + noise * k) * k ** 2


def bass_note(freq: float, dur: float) -> np.ndarray:
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = 2 * ((freq * t) % 1.0) - 1
    s = lowpass_fast(s, 260)
    return np.tanh(s * 3) * np.exp(-t * 5) * 0.6


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--edit", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    edit = json.load(open(args.edit, encoding="utf-8"))
    m = edit["music"]
    # Cue times come from the clip list: each clip may carry "cue" (build,
    # drop, silence, title) and "hit" (an impact on its first frame).
    starts: list[float] = []
    t0 = 0.0
    for c in edit["clips"]:
        starts.append(t0)
        t0 += float(c["dur"])
    total = t0
    cues = {str(c["cue"]): starts[i] for i, c in enumerate(edit["clips"]) if c.get("cue")}
    m = dict(m)
    m["hits"] = [starts[i] for i, c in enumerate(edit["clips"]) if c.get("hit")]
    rng = np.random.default_rng(2004)
    buf = np.zeros(int((total + 1.0) * SR))
    bpm = float(m["bpm"])
    beat = 60.0 / bpm
    build_at, drop_at = cues["build"], cues["drop"]
    silence_at, title_at = cues["silence"], cues["title"]

    # Opening: drone and a clock-like tick until the drop.
    add(buf, drone(drop_at + 0.5) * np.minimum(np.arange(int((drop_at + 0.5) * SR)) / (SR * 2.5), 1.0), 0.0, 0.9)
    t = 0.0
    while t < drop_at:
        add(buf, tick(rng), t, 0.5 if t < build_at else 0.8)
        t += beat
    # Build: kicks on every beat, getting louder, then a riser into the drop.
    t = build_at
    while t < drop_at - 0.01:
        k = (t - build_at) / max(drop_at - build_at, 0.1)
        add(buf, kick(rng), t, 0.45 + 0.4 * k)
        t += beat
    add(buf, riser(drop_at - build_at, rng), build_at, 0.9)
    # Montage: driving pattern (kick on beats, bass on off-beats in a minor
    # riff) from the drop to the silence before the title.
    riff = [41.2, 41.2, 49.0, 41.2, 55.0, 41.2, 49.0, 46.25]
    t = drop_at
    i = 0
    while t < silence_at - 0.01:
        add(buf, kick(rng), t, 0.8)
        add(buf, bass_note(riff[i % len(riff)], beat * 0.9), t + beat / 2, 0.7)
        add(buf, tick(rng), t + beat / 2, 0.6)
        t += beat
        i += 1
    add(buf, braam(4.0), drop_at, 0.9)
    # An impact on every listed cut inside the montage.
    for h in m.get("hits", []):
        add(buf, impact(rng, 0.8), float(h), 0.7)
    add(buf, riser(3.0, rng), silence_at - 3.0, 0.8)
    # Silence, then the title hit and its tail.
    add(buf, impact(rng, 1.2), title_at, 1.0)
    add(buf, braam(6.0, 36.7), title_at, 1.0)
    end = len(buf)
    # Duck everything between silence_at and title_at to near nothing.
    a, b = int(silence_at * SR), int(title_at * SR)
    fade = np.linspace(1.0, 0.0, max(1, int(0.08 * SR)))
    buf[a:a + len(fade)] *= fade
    buf[a + len(fade):b] *= 0.0
    # Fade out at the very end.
    fo = int(1.5 * SR)
    buf[end - fo:] *= np.linspace(1.0, 0.0, fo)
    buf /= max(1e-6, np.max(np.abs(buf))) / 0.9
    stereo = np.stack([buf, np.roll(buf, int(0.012 * SR)) * 0.96], axis=1)
    pcm = (np.clip(stereo, -1, 1) * 32767).astype(np.int16)
    with wave.open(args.out, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print(f"score: {total:.1f}s -> {args.out}")


if __name__ == "__main__":
    main()
