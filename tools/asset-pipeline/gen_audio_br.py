#!/usr/bin/env python3
"""Brazilian-region music and sounds for DEAD CITY – ÚLTIMO SOBREVIVENTE (v0.9).

Everything is synthesised from scratch with numpy, using the DSP toolkit of
``gen_audio.py`` (filters, modal/Karplus-Strong/additive synthesis, synthetic
reverbs, the ``fold``/circular-convolution loop helpers and the WAV writer).
No samples, no speech, no existing melodies: every melody, riff, groove and
chord sequence below was written for this game.

Output (same formats as gen_audio.py)
  * music/br_*.wav     16-bit stereo 32000 Hz seamless loops, mastered to the
                       mean integrated loudness of the existing music loops
                       (MUSIC_TARGET_LUFS) with true peak <= -6 dBTP.
  * sfx/*.wav          16-bit mono 22050 Hz one-shots, peak -1 dBFS (like
                       gen_audio.finish_oneshot). The looping sfx (trio_som,
                       orelhao_toque) are seamless; moto_engine_loop is
                       mastered like the ambient engine loops.
  * ambient/beach_loop.wav  16-bit stereo 22050 Hz seamless bed, mastered with
                       gen_audio.finish_loop (peak -6 dBFS / RMS -20 dBFS).

Determinism: each file has its own RNG seeded from the CRC32 of its name
(gen_audio.rng_for), so a re-run writes byte-identical files.

Usage
    python3 tools/asset-pipeline/gen_audio_br.py               # render all, update audio.json, verify
    python3 tools/asset-pipeline/gen_audio_br.py --only br_samba rojao
    python3 tools/asset-pipeline/gen_audio_br.py --verify      # measure existing files only
    python3 tools/asset-pipeline/gen_audio_br.py --png DIR     # also write waveform/spectrogram PNGs

gen_audio.py keeps these ids in audio.json when it rewrites the manifest (it
calls ``add_ids``); it does not render these files.
"""

from __future__ import annotations

import argparse
import json
import math
import re
import sys
import time
import zlib
from functools import lru_cache
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_audio as G  # noqa: E402
from gen_audio import (  # noqa: E402
    SR, SR_MUS, TAU, add, bq, bq_coefs, bq_ir, circconv, colored, crackle, dbg, env_ad, env_pts,
    fades, fftconv, finish_loop, finish_oneshot, fold, hp, lfo_noise, lp, m_bp, m_glog, m_hp, m_lp,
    m_peak, make_ir, metal_click, modal, nextpow2, norm, nrms, ns, pan, peak, plfo, poisson_times, read_wav,
    reverb, rms, sat, scatter, sfilt, stft_filter, tv, write_wav,
)

OUT = G.OUT
MUSIC_TARGET_LUFS = -20.5   # mean integrated loudness of menu_theme/explore_day/explore_night/tension_loop
MUSIC_TP_CEIL = -6.0        # existing music peaks at -6.0 dBFS


# =============================================================================
# Metering: ITU-R BS.1770-4 loudness, true peak, loop seam
# =============================================================================

def _kweight_irs(sr: int):
    """Impulse responses of the two K-weighting biquads (shelf + RLB high-pass) for any rate."""
    G_db, Q1, fc1 = 3.999843853973347, 0.7071752369554196, 1681.974450955533
    A = 10 ** (G_db / 40.0)
    w0 = TAU * fc1 / sr
    al = math.sin(w0) / (2 * Q1)
    c = math.cos(w0)
    b = np.array([A * ((A + 1) + (A - 1) * c + 2 * math.sqrt(A) * al),
                  -2 * A * ((A - 1) + (A + 1) * c),
                  A * ((A + 1) + (A - 1) * c - 2 * math.sqrt(A) * al)])
    a = np.array([(A + 1) - (A - 1) * c + 2 * math.sqrt(A) * al,
                  2 * ((A - 1) - (A + 1) * c),
                  (A + 1) - (A - 1) * c - 2 * math.sqrt(A) * al])
    h1 = bq_ir(b / a[0], a / a[0], sr, maxlen=sr)
    Q2, fc2 = 0.5003270373238773, 38.13547087602444
    w0 = TAU * fc2 / sr
    al = math.sin(w0) / (2 * Q2)
    c = math.cos(w0)
    b = np.array([(1 + c) / 2, -(1 + c), (1 + c) / 2])
    a = np.array([1 + al, -2 * c, 1 - al])
    h2 = bq_ir(b / a[0], a / a[0], sr, maxlen=2 * sr)
    return h1, h2


def lufs_integrated(x: np.ndarray, sr: int) -> float:
    """Gated integrated loudness (LUFS) per BS.1770-4: 400 ms blocks, 75 % overlap,
    absolute gate -70 LUFS, relative gate -10 LU. Mono or (C, n)."""
    x = np.atleast_2d(np.asarray(x, float))
    h1, h2 = _kweight_irs(sr)
    y = fftconv(fftconv(x, h1)[..., :x.shape[-1]], h2)[..., :x.shape[-1]]
    blk, hop = int(round(0.4 * sr)), int(round(0.1 * sr))
    n = y.shape[-1]
    if n < blk:
        return -float("inf")
    cs = np.concatenate([np.zeros((y.shape[0], 1)), np.cumsum(y * y, axis=-1)], axis=-1)
    starts = np.arange(0, n - blk + 1, hop)
    z = (cs[:, starts + blk] - cs[:, starts]) / blk          # (C, J) mean squares
    zs = z.sum(axis=0)                                      # channel weights 1.0 (L, R, mono)
    with np.errstate(divide="ignore"):
        lj = -0.691 + 10 * np.log10(zs + 1e-30)
    keep = lj > -70.0
    if not keep.any():
        return -float("inf")
    gamma_r = -0.691 + 10 * math.log10(zs[keep].mean()) - 10.0
    keep2 = keep & (lj > gamma_r)
    return -0.691 + 10 * math.log10(zs[keep2].mean())


@lru_cache(maxsize=4)
def _tp_kernels(os_: int = 4, taps: int = 48):
    """Polyphase windowed-sinc interpolators (one per fractional phase)."""
    half = taps // 2
    ks = []
    for p in range(1, os_):
        frac = p / os_
        k = np.arange(-half + 1, half + 1) - frac
        h = np.sinc(k) * np.kaiser(len(k), 8.0)
        ks.append(h / h.sum())
    return ks, half


def true_peak_db(x: np.ndarray, sr: int = 0, circular: bool = False) -> float:
    """4x oversampled peak (dBTP-ish, like BS.1770 Annex 2). circular=True wraps the ends (loops)."""
    x = np.atleast_2d(np.asarray(x, float))
    ks, half = _tp_kernels()
    pk = float(np.max(np.abs(x)))
    for c in range(x.shape[0]):
        s = x[c]
        if circular:
            sp = np.concatenate([s[-half:], s, s[:half]])
        else:
            sp = np.concatenate([np.zeros(half), s, np.zeros(half)])
        for h in ks:
            v = np.convolve(sp, h[::-1], "valid")
            pk = max(pk, float(np.max(np.abs(v))))
    return 20 * math.log10(max(pk, 1e-12))


def seam_stats(x: np.ndarray) -> dict:
    """Wrap-point discontinuity of a loop versus its ordinary sample-to-sample steps."""
    x = np.atleast_2d(np.asarray(x, float))
    d = np.abs(np.diff(x, axis=1))
    seam = float(np.max(np.abs(x[:, 0] - x[:, -1])))
    p995 = float(np.percentile(d, 99.5))
    near = np.concatenate([d[:, :256], d[:, -256:]], axis=1)
    return dict(seam=seam, p50=float(np.median(d)), p995=p995, local_max=float(near.max()),
                ok=seam <= max(p995, 0.002))


def reference_music_lufs() -> float:
    """Mean integrated loudness of the existing music loops (same meter), the target for br_*."""
    vals = []
    for name in ("menu_theme", "explore_day", "explore_night", "tension_loop"):
        p = OUT / "music" / f"{name}.wav"
        if p.exists():
            x, sr = read_wav(p)
            vals.append(lufs_integrated(x, sr))
    return float(np.mean(vals)) if vals else MUSIC_TARGET_LUFS


# =============================================================================
# Mastering
# =============================================================================

def _running_min_circ(x: np.ndarray, w: int) -> np.ndarray:
    """m[i] = min(x[i:i+w]) with circular wrap (van Herk / Gil-Werman, O(n))."""
    n = len(x)
    w = max(1, min(int(w), n))
    nb = -(-(n + w) // w)
    xp = np.concatenate([x, x[:nb * w - n]]) if nb * w > n else x.copy()
    while len(xp) < nb * w:
        xp = np.concatenate([xp, x])[:nb * w]
    blocks = xp.reshape(nb, w)
    pre = np.minimum.accumulate(blocks, axis=1).reshape(-1)
    suf = np.minimum.accumulate(blocks[:, ::-1], axis=1)[:, ::-1].reshape(-1)
    i = np.arange(n)
    return np.minimum(suf[i], pre[i + w - 1])


def limit_circular(x: np.ndarray, sr: int, ceiling_db: float, look: float = 0.008, hold: float = 0.05) -> np.ndarray:
    """Zero-overshoot look-ahead peak limiter for loops (all ops circular, so seams stay seamless).

    The gain is the running minimum of the required gain over [n - hold, n + look],
    smoothed by a Hann window no wider than the look-ahead: every output sample is
    therefore guaranteed to be at or under the ceiling.
    """
    x = np.atleast_2d(np.asarray(x, float))
    c = dbg(ceiling_db)
    a = np.max(np.abs(x), axis=0)
    g = np.minimum(1.0, c / np.maximum(a, 1e-12))
    if g.min() >= 1.0:
        return x
    A = max(1, int(look * sr))
    R = max(A, int(hold * sr))
    m = np.roll(_running_min_circ(g, R + A + 1), R)        # min over [n-R, n+A]
    win = np.hanning(2 * A + 3)[1:-1]
    win /= win.sum()
    k = np.zeros(len(m))
    k[:A + 1] = win[A:]
    k[-A:] = win[:A]
    gs = np.fft.irfft(np.fft.rfft(m) * np.fft.rfft(k), len(m))
    gs = np.minimum(gs, g)                                  # numerical safety
    return x * gs[None, :]


def master_music(x: np.ndarray, sr: int, target_lufs: float, tp_ceil: float = MUSIC_TP_CEIL) -> np.ndarray:
    """Loop-safe mastering: circular HPF/DC removal, gain to target LUFS, circular limiter so the
    4x-oversampled peak stays under tp_ceil. Iterates gain and limiter (limiting lowers loudness)."""
    x = sfilt(np.asarray(x, float), sr, lambda f: m_hp(f, 25.0, 2), circular=True)
    x = x - np.mean(x, axis=-1, keepdims=True)
    gain = dbg(target_lufs - lufs_integrated(x, sr))
    ceil = tp_ceil - 0.2
    y = x * gain
    for _ in range(10):
        y = limit_circular(x * gain, sr, ceil)
        tp = true_peak_db(y, sr, circular=True)
        if tp > tp_ceil - 0.02:
            ceil -= (tp - tp_ceil) + 0.05
            continue
        err = target_lufs - lufs_integrated(y, sr)
        if abs(err) < 0.05:
            break
        gain *= dbg(err)
    return y


def finish_sfx_loop(x: np.ndarray, sr: int, peak_db: float = -1.0) -> np.ndarray:
    """Seamless one-file loop played as an sfx: circular HPF, DC removal, peak normalised."""
    x = sfilt(np.asarray(x, float), sr, lambda f: m_hp(f, 25.0, 2), circular=True)
    x = x - np.mean(x, axis=-1, keepdims=True)
    return norm(x, dbg(peak_db))


# =============================================================================
# Score helpers: notes, sequences, groove grid, loop buffer, chords
# =============================================================================

def m2f(m: float) -> float:
    """MIDI note number -> Hz (equal temperament, A4 = 440)."""
    return 440.0 * 2 ** ((m - 69) / 12)


def seq(text: str) -> list[tuple[int, int, int | None]]:
    """Melody shorthand 'r:2 E5:2 A5:3' -> [(start, dur, midi|None)] in sixteenths ('|' ignored)."""
    out, pos = [], 0
    for tok in text.split():
        if tok == "|":
            continue
        name, d = tok.split(":")
        out.append((pos, int(d), None if name == "r" else G.midi(name)))
        pos += int(d)
    return out


def seq_steps(s: list) -> int:
    return s[-1][0] + s[-1][1] if s else 0


class Groove:
    """Tempo grid in sixteenths with a per-position micro-timing template (fractions of a beat,
    one value per sixteenth of the beat) and gaussian human jitter (ms)."""

    def __init__(self, bpm: float, rng, micro=(0.0, 0.0, 0.0, 0.0), jitter_ms: float = 5.0):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.s16 = self.beat / 4.0
        self.micro = micro
        self.rng = rng
        self.jit = jitter_ms / 1000.0

    def t(self, step: float, jit: float = 1.0) -> float:
        """Seconds for a (possibly fractional) sixteenth index, with feel and jitter."""
        i = int(math.floor(step + 1e-9))
        off = self.micro[i % len(self.micro)] * self.beat
        j = 0.0
        if jit > 0 and self.jit > 0:
            j = float(np.clip(self.rng.normal(0.0, self.jit * jit), -2.5 * self.jit * jit, 2.5 * self.jit * jit))
        return step * self.s16 + off + j

    def vel(self, v: float, spread: float = 0.07) -> float:
        """Humanised velocity."""
        return float(np.clip(v * (1.0 + self.rng.normal(0.0, spread)), 0.02, 1.25))


class Loop:
    """Loop buffer of exactly L seconds. Every event wraps around the end, so tails and
    early (micro-timed) notes land on the other side of the seam: the loop is seamless."""

    def __init__(self, L: float, sr: int = SR_MUS, ch: int = 2):
        self.L = L
        self.sr = sr
        self.n = ns(L, sr)
        self.buf = np.zeros((ch, self.n)) if ch == 2 else np.zeros(self.n)

    def put(self, t: float, sig, gain: float = 1.0, pn: float = 0.0):
        sig = np.asarray(sig, float)
        pos = int(round(t * self.sr))
        if self.buf.ndim == 2 and sig.ndim == 1:
            add(self.buf, pos, sig, gain * pan(pn), wrap=True)
        else:
            add(self.buf, pos, sig * gain, wrap=True)


_QUAL = {  # chord quality -> intervals above the root (first = third, then fifth, seventh, tensions)
    "": (4, 7), "m": (3, 7), "7": (4, 7, 10), "7M": (4, 7, 11), "m7": (3, 7, 10), "m6": (3, 7, 9),
    "6": (4, 7, 9), "m7b5": (3, 6, 10), "dim7": (3, 6, 9), "7b9": (4, 10, 13), "7(9)": (4, 10, 14),
    "7(13)": (4, 10, 21), "7(b13)": (4, 10, 20), "7(#11)": (4, 10, 18), "maj7(9)": (4, 11, 14),
    "m7(9)": (3, 10, 14), "7sus4": (5, 7, 10), "m(add9)": (3, 7, 14), "7M(9)": (4, 11, 14),
}


def chord(sym: str):
    """'F#m7b5' / 'Am/G' -> (root_pc, bass_pc, intervals)."""
    body, _, slash = sym.partition("/")
    m = re.match(r"([A-G][#b]?)(.*)$", body)
    root = G.midi(m[1] + "4") % 12
    q = m[2]
    if q not in _QUAL:
        raise ValueError(f"unknown chord quality {sym}")
    bass = G.midi(slash + "4") % 12 if slash else root
    return root, bass, _QUAL[q]


def chord_pcs(sym: str) -> set[int]:
    root, _, iv = chord(sym)
    return {root} | {(root + i) % 12 for i in iv}


def near(pc: int, around: int) -> int:
    """MIDI note of pitch class pc closest to the MIDI note `around`."""
    base = around - ((around - pc) % 12)
    return base if around - base <= 6 else base + 12


def voicing_for_strings(sym: str, opens: tuple, prev: list | None, max_fret: int = 7, span: int = 4) -> list[int]:
    """Picks one chord tone per string (open..open+max_fret): small fret span, third and
    seventh present, smooth voice leading from the previous voicing."""
    root, _, iv = chord(sym)
    pcs = [(root + i) % 12 for i in iv]
    char = [iv[0]] + [i for i in iv[1:] if i % 12 != 7]          # third + everything but a plain fifth
    want = {(root + i) % 12 for i in char}
    allowed = {root} | set(pcs)
    cands = [[o + f for f in range(max_fret + 1) if (o + f) % 12 in allowed] for o in opens]
    best, best_s = None, 1e9
    import itertools
    for combo in itertools.product(*cands):
        frets = [c - o for c, o in zip(combo, opens)]
        fr = [f for f in frets if f > 0]
        sp = (max(fr) - min(fr)) if fr else 0
        if sp > span:
            continue
        got = {c % 12 for c in combo}
        miss = len(want - got) * 5 + (0 if root in got else 5.0)
        vl = sum(abs(a - b) for a, b in zip(combo, prev)) * 0.25 if prev else 0.0
        s = sp * 1.0 + miss + vl + 0.05 * sum(frets)
        if s < best_s:
            best, best_s = list(combo), s
    if best is None:
        raise ValueError(f"no voicing for {sym}")
    return best


# =============================================================================
# Percussion
# =============================================================================

MEMBRANE = (1.0, 1.59, 2.14, 2.30, 2.65, 2.92, 3.16, 3.50)
mx = G.mix   # sum of 1-D signals of different lengths (zero-padded)


def membrane(rng, sr: int, f0: float, dur: float, decay: float, n_modes: int = 6, bright: float = 0.5,
             bend: float = 0.0, bend_tau: float = 0.03, strike_w: float = 0.001, ratios=MEMBRANE,
             decay_pow: float = 0.8) -> np.ndarray:
    """Struck membrane: decaying modes (circular-membrane ratios) with a tension pitch drop,
    excited by a half-sine force pulse whose width sets the mallet/stick hardness."""
    n = ns(dur, sr)
    t = tv(n, sr)
    pb = t + bend * bend_tau * (1 - np.exp(-t / bend_tau))     # integral of (1 + bend e^-t/tau)
    out = np.zeros(n)
    for k, r in enumerate(ratios[:n_modes]):
        f = f0 * r * rng.uniform(0.993, 1.007)
        if f * (1 + bend) > 0.45 * sr:
            break
        a = (1.0 / (1 + k)) ** (1.6 - 1.2 * bright)
        out += a * np.sin(TAU * f * pb + rng.uniform(0, 0.4)) * np.exp(-t / (decay / r ** decay_pow))
    m = max(2, ns(strike_w, sr))
    p = np.sin(np.pi * (np.arange(m) + 0.5) / m)
    out = fftconv(p / p.sum(), out)[:n]
    k = max(2, n // 8)
    out[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    return out


def noise_hit(rng, sr: int, dur: float, tau: float, lo: float, hi: float, attack: float = 0.0004) -> np.ndarray:
    """Band-limited noise burst with an exponential decay."""
    n = ns(dur, sr)
    t = tv(n, sr)
    x = rng.standard_normal(n) * np.exp(-t / tau) * (1 - np.exp(-t / attack))
    x = sfilt(x, sr, lambda f: m_hp(f, lo, 2) * m_lp(f, min(hi, 0.45 * sr), 2))
    k = max(2, n // 8)
    x[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    return x


class Kit:
    """Pre-rendered round-robin variants per drum stroke and velocity layer (keeps hits varied
    without synthesising thousands of them)."""

    def __init__(self, rng, sr: int, variants: int = 6, layers=(0.4, 0.7, 1.0)):
        self.rng, self.sr, self.variants, self.layers = rng, sr, variants, layers
        self.cache: dict = {}

    def hit(self, name: str, vel: float, maker) -> np.ndarray:
        if name not in self.cache:
            self.cache[name] = {L: [maker(self.rng, self.sr, L) for _ in range(self.variants)] for L in self.layers}
        L = min(self.layers, key=lambda q: abs(q - vel))
        v = self.cache[name][L][int(self.rng.integers(self.variants))]
        return v * (vel / L)


def mk_surdo(f0: float, open_: bool = True, size: float = 1.0):
    """Surdo (big samba bass drum, felt mallet). open_=False is the hand-muted 'abafado' stroke."""
    def fn(rng, sr, vel):
        dur = 1.8 * size if open_ else 0.4
        dec = (0.55 * size if open_ else 0.085)
        body = membrane(rng, sr, f0 * rng.uniform(0.99, 1.01), dur, dec, 6, 0.15 + 0.3 * vel,
                        0.08 + 0.08 * vel, 0.05, 0.0024)
        thud = noise_hit(rng, sr, 0.15, 0.014, 35, 700)
        skin = noise_hit(rng, sr, 0.06, 0.004, 250, 2600)
        out = mx(norm(body), 0.22 * norm(thud), (0.05 if open_ else 0.14) * (0.5 + vel) * norm(skin))
        return norm(out) * vel
    return fn


def mk_tamborim(muted: bool = False):
    """Tamborim: tiny high-tension frame drum hit with a stick (sharp 'tak')."""
    def fn(rng, sr, vel):
        body = membrane(rng, sr, 640 * rng.uniform(0.98, 1.02), 0.16, 0.012 if muted else 0.032, 6,
                        0.6 + 0.3 * vel, 0.03, 0.01, 0.00025)
        stick = noise_hit(rng, sr, 0.03, 0.0012, 1500, 9500)
        return norm(mx(norm(body), (0.35 + 0.3 * vel) * norm(stick))) * vel
    return fn


def mk_caixa(rim: bool = False):
    """Caixa (samba snare): head modes, snare-wire rattle, optional rim crack."""
    def fn(rng, sr, vel):
        head = membrane(rng, sr, 205 * rng.uniform(0.98, 1.02), 0.35, 0.05, 6, 0.45 + 0.3 * vel, 0.04, 0.01, 0.0005)
        n = ns(0.35, sr)
        sn = noise_hit(rng, sr, 0.35, 0.05 + 0.07 * vel, 1600, 9500, attack=0.0015)
        sn = np.concatenate([np.zeros(ns(0.0015, sr)), sn])[:n]
        out = (0.55 + 0.25 * vel) * norm(head) + (0.55 + 0.5 * (1 - vel)) * norm(sn)
        if rim:
            r = modal(sr, 0.08, [(f * rng.uniform(.97, 1.03), d, a) for f, d, a in
                                 ((910, 0.02, 1.0), (1730, 0.014, 0.7), (2890, 0.01, 0.5), (4300, 0.007, 0.3))], rng)
            out = mx(out, 0.6 * norm(r))
        return norm(out) * vel
    return fn


def jingles(rng, sr: int, dur: float = 0.2) -> np.ndarray:
    """Pandeiro platinelas: a cluster of tiny metal-on-metal impacts plus a bright hiss."""
    n = ns(dur, sr)
    out = np.zeros(n)
    top = 0.45 * sr
    for _ in range(int(rng.integers(4, 8))):
        modes = [(f * rng.uniform(0.93, 1.07), rng.uniform(0.01, 0.045), rng.uniform(0.4, 1.0))
                 for f in (4300, 5600, 6900, 8300, 9800, 11600, 13400) if f * 1.07 < top]
        add(out, ns(rng.exponential(0.003) + rng.uniform(0, 0.007), sr), rng.uniform(0.3, 1.0) * modal(sr, dur * 0.8, modes, rng))
    hiss = noise_hit(rng, sr, dur, rng.uniform(0.018, 0.035), 3500, 13000)
    return norm(norm(out) + 0.7 * norm(hiss))


def mk_pandeiro(kind: str):
    """Pandeiro strokes: thumb (polegar), tip (ponta dos dedos), heel (base), slap (tapa),
    open (grave aberto)."""
    def fn(rng, sr, vel):
        if kind == "thumb":
            body = membrane(rng, sr, 160 * rng.uniform(.98, 1.02), 0.35, 0.08, 6, 0.3, 0.05, 0.02, 0.0018)
            out = mx(norm(body), 0.6 * jingles(rng, sr))
        elif kind == "tip":
            body = membrane(rng, sr, 230 * rng.uniform(.98, 1.02), 0.2, 0.03, 6, 0.6, 0.02, 0.01, 0.0008)
            out = mx(0.3 * norm(body), jingles(rng, sr))
        elif kind == "heel":
            body = membrane(rng, sr, 125 * rng.uniform(.98, 1.02), 0.25, 0.045, 5, 0.1, 0.04, 0.02, 0.003)
            out = mx(norm(body), 0.3 * jingles(rng, sr))
        elif kind == "slap":
            body = membrane(rng, sr, 260 * rng.uniform(.98, 1.02), 0.14, 0.025, 7, 0.95, 0.02, 0.01, 0.0003)
            crack = noise_hit(rng, sr, 0.06, 0.006, 700, 6000)
            out = mx(norm(mx(norm(body), 0.8 * norm(crack))), 0.55 * jingles(rng, sr))
        else:  # open bass
            body = membrane(rng, sr, 108 * rng.uniform(.98, 1.02), 0.8, 0.2, 6, 0.25, 0.12, 0.04, 0.002)
            out = mx(norm(body), 0.45 * jingles(rng, sr))
        return norm(out) * vel
    return fn


def mk_shaker(center: float = 6000.0, q: float = 0.8, decay: float = 0.024, grains: float = 4000.0):
    """Ganzá / chocalho stroke: beads hitting the end of the tube."""
    def fn(rng, sr, vel):
        dur = 0.12
        n = ns(dur, sr)
        t = tv(n, sr)
        att = rng.uniform(0.004, 0.008)
        env = (1 - np.exp(-t / att)) * np.exp(-t / (decay * rng.uniform(0.85, 1.15)))
        x = rng.standard_normal(n) * env + 2.0 * crackle(rng, n, sr, grains, env, 1.5)
        c = min(center * rng.uniform(0.92, 1.08), 0.36 * sr)
        x = sfilt(x, sr, lambda f: m_bp(f, c, q) * m_hp(f, 1800, 2))
        return fades(norm(x), sr, 0.0, 0.03) * vel
    return fn


def mk_agogo(f: float):
    """Agogô bell (one cone)."""
    def fn(rng, sr, vel):
        modes = [(f * r * rng.uniform(.997, 1.003), d, a) for r, d, a in
                 ((1.0, 0.5, 1.0), (2.71, 0.22, 0.4), (4.15, 0.11, 0.25), (5.93, 0.06, 0.14))]
        s = G.strike(sr, modes, 0.9, 0.00025, rng, noise=0.2)
        click = noise_hit(rng, sr, 0.02, 0.0008, 2500, 11000)
        return norm(mx(norm(s), 0.2 * norm(click))) * vel
    return fn


def mk_repique(rim: bool = False):
    """Repinique (high, ringing samba drum, stick)."""
    def fn(rng, sr, vel):
        body = membrane(rng, sr, 330 * rng.uniform(.98, 1.02), 0.4, 0.12, 7, 0.55 + 0.3 * vel, 0.04, 0.015, 0.0004)
        out = norm(body)
        if rim:
            out = mx(out, 0.5 * norm(noise_hit(rng, sr, 0.05, 0.004, 1200, 8000)))
        return norm(out) * vel
    return fn


def mk_timbal(kind: str):
    """Timbal / timbau (Bahian hand drum): 'slap', 'open', 'bass'."""
    def fn(rng, sr, vel):
        if kind == "slap":
            body = membrane(rng, sr, 420 * rng.uniform(.97, 1.03), 0.15, 0.02, 7, 1.0, 0.02, 0.01, 0.0003)
            out = mx(norm(body), 0.9 * norm(noise_hit(rng, sr, 0.06, 0.005, 900, 7000)))
        elif kind == "open":
            out = membrane(rng, sr, 300 * rng.uniform(.98, 1.02), 0.45, 0.13, 6, 0.5, 0.03, 0.015, 0.0012)
        else:
            out = membrane(rng, sr, 112 * rng.uniform(.98, 1.02), 0.5, 0.1, 5, 0.2, 0.08, 0.02, 0.003)
        return norm(out) * vel
    return fn


def mk_zabumba(kind: str):
    """Zabumba: 'bass' (felt maceta on the top head), 'mute' (muted maceta), 'bacalhau' (thin
    stick on the bottom head)."""
    def fn(rng, sr, vel):
        if kind == "bacalhau":
            body = membrane(rng, sr, 330 * rng.uniform(.97, 1.03), 0.12, 0.016, 7, 0.9, 0.02, 0.01, 0.00025)
            out = mx(norm(body), 0.8 * norm(noise_hit(rng, sr, 0.04, 0.003, 1800, 9000)))
        else:
            muted = kind == "mute"
            body = membrane(rng, sr, 66 * rng.uniform(.99, 1.01), 0.9 if not muted else 0.3, 0.3 if not muted else 0.07,
                            6, 0.2 + 0.3 * vel, 0.1, 0.035, 0.002)
            out = mx(norm(body), 0.2 * norm(noise_hit(rng, sr, 0.1, 0.01, 40, 900)),
                     0.06 * norm(noise_hit(rng, sr, 0.05, 0.003, 300, 3000)))
        return norm(out) * vel
    return fn


TRI_MODES = (1240, 2870, 4530, 5880, 7250, 8660, 10050, 11420, 12880, 14300)


def mk_triangle(open_: bool):
    """Triângulo (steel triangle): open stroke rings, closed stroke is choked by the hand."""
    def fn(rng, sr, vel):
        modes = []
        for i, f in enumerate(TRI_MODES):
            if f * 1.01 > 0.45 * sr:
                break
            d = (0.22 / (1 + 0.12 * i)) if open_ else (0.03 / (1 + 0.1 * i))
            modes.append((f * rng.uniform(.995, 1.005), d, rng.uniform(0.5, 1.0) / (1 + 0.25 * i)))
        s = G.strike(sr, modes, 0.6 if open_ else 0.1, 0.00006, rng, noise=0.3)
        return norm(s) * vel
    return fn


def mk_brush(kind: str):
    """Brushes on a snare: 'tap' (brush hit) or 'swish' (short sweep)."""
    def fn(rng, sr, vel):
        if kind == "tap":
            sn = noise_hit(rng, sr, 0.25, 0.05, 1500, 9000, attack=0.003)
            head = membrane(rng, sr, 200, 0.2, 0.04, 5, 0.2, 0.02, 0.01, 0.002)
            return norm(mx(norm(sn), 0.25 * norm(head))) * vel
        dur = 0.16
        n = ns(dur, sr)
        e = np.sin(np.pi * np.arange(n) / n) ** 2
        x = (rng.standard_normal(n) + 1.5 * crackle(rng, n, sr, 3000, None, 1.5)) * e
        x = sfilt(x, sr, lambda f: m_bp(f, 3800, 0.5) * m_hp(f, 900, 2))
        return norm(x) * vel
    return fn


def mk_rimclick():
    """Cross-stick (rim click)."""
    def fn(rng, sr, vel):
        modes = [(f * rng.uniform(.97, 1.03), d, a) for f, d, a in
                 ((540, 0.03, 1.0), (1380, 0.02, 0.7), (2150, 0.014, 0.5), (3350, 0.009, 0.3))]
        s = G.strike(sr, modes, 0.12, 0.0003, rng, noise=0.3)
        return norm(mx(norm(s), 0.3 * norm(noise_hit(rng, sr, 0.02, 0.001, 2000, 9000)))) * vel
    return fn


def mk_kick_soft():
    """Soft felt-beater bass drum (bossa)."""
    def fn(rng, sr, vel):
        body = membrane(rng, sr, 54 * rng.uniform(.98, 1.02), 0.6, 0.16, 4, 0.1, 0.3, 0.02, 0.004)
        return norm(body) * vel
    return fn


def mk_hat_foot():
    """Hi-hat pedal 'chick'."""
    def fn(rng, sr, vel):
        modes = [(f * rng.uniform(.95, 1.05), 0.012, a) for f, a in ((3100, 1.0), (4700, 0.8), (6900, 0.7), (8800, 0.5))]
        s = modal(sr, 0.06, modes, rng)
        return norm(norm(s) + 0.6 * norm(noise_hit(rng, sr, 0.06, 0.012, 4000, 11000))) * vel
    return fn


def mk_conga(kind: str):
    """Atabaque (tall Afro-Brazilian hand drum): 'open', 'bass', 'slap', 'mute'."""
    def fn(rng, sr, vel):
        if kind == "open":
            out = membrane(rng, sr, 185 * rng.uniform(.98, 1.02), 0.6, 0.2, 6, 0.4, 0.03, 0.02, 0.0015)
        elif kind == "bass":
            out = membrane(rng, sr, 88 * rng.uniform(.98, 1.02), 0.6, 0.16, 5, 0.15, 0.08, 0.03, 0.004)
        elif kind == "slap":
            b = membrane(rng, sr, 260 * rng.uniform(.98, 1.02), 0.15, 0.02, 7, 1.0, 0.02, 0.01, 0.0003)
            out = mx(norm(b), 0.8 * norm(noise_hit(rng, sr, 0.05, 0.005, 800, 6500)))
        else:
            out = membrane(rng, sr, 190 * rng.uniform(.98, 1.02), 0.15, 0.03, 6, 0.4, 0.02, 0.01, 0.0015)
        return norm(out) * vel
    return fn


# =============================================================================
# Pitched instruments
# =============================================================================

def pluck(rng, f: float, dur: float, sr: int, bright: float = 0.5, damping: float = 0.996,
          release: float = 0.04) -> np.ndarray:
    """Karplus-Strong string (gen_audio.ks_pluck) damped at note-off: rings for `dur`, then a
    finger/palm mute with time constant `release`."""
    tail = max(0.03, 5 * release)
    s = G.ks_pluck(rng, f, dur + tail + 0.21, sr, bright, damping)
    n = ns(dur + tail, sr)
    s = s[:n].copy()
    a = min(ns(dur, sr), n - 1)
    s[a:] *= np.exp(-np.arange(n - a) / max(1.0, release * sr))
    k = max(2, min(64, (n - a) // 2))
    s[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    return s


class PluckBank:
    """Caches a few Karplus-Strong variants per (note, articulation) so long strummed parts
    stay cheap without machine-gun repetition."""

    def __init__(self, rng, sr: int, bright: float, damping: float, variants: int = 3):
        self.rng, self.sr, self.bright, self.damping, self.variants = rng, sr, bright, damping, variants
        self.cache: dict = {}

    def get(self, midi_note: int, dur_q: float, release: float = 0.04) -> np.ndarray:
        key = (midi_note, round(dur_q, 2), release)
        if key not in self.cache:
            self.cache[key] = [pluck(self.rng, m2f(midi_note), dur_q, self.sr, self.bright * self.rng.uniform(0.9, 1.1),
                                     self.damping, release) for _ in range(self.variants)]
        return self.cache[key][int(self.rng.integers(self.variants))]


def strum(bank: PluckBank, notes: list, dur: float, vel: float, down: bool, spread: float,
          rng, muted: bool = False) -> tuple[np.ndarray, list]:
    """Strummed chord: strings hit one after another (down = low to high). Muted strokes are
    short 'chk' chops. Returns (signal, per-string onset offsets)."""
    sr = bank.sr
    order = notes if down else notes[::-1]
    d = 0.035 if muted else dur
    parts = []
    for i, m in enumerate(order):
        off = i * spread * rng.uniform(0.75, 1.25)
        g = vel * (0.85 + 0.3 * rng.random()) * (1.0 if (i == 0 or not muted) else 0.8)
        parts.append((off, g * bank.get(m, round(d * 20) / 20, 0.012 if muted else 0.05)))
    n = max(ns(o, sr) + len(s) for o, s in parts)
    out = np.zeros(n)
    for o, s in parts:
        add(out, ns(o, sr), s)
    if muted:
        chk = noise_hit(rng, sr, 0.05, 0.008, 600, 5000)
        add(out, 0, 0.35 * vel * norm(chk) * peak(out))
    return out, [p[0] for p in parts]


def phrase_groups(events: list, gap: float = 0.03) -> list[list]:
    """Splits (t_on, t_off, midi, vel) events into legato phrases (gap below `gap` seconds)."""
    events = sorted(events)
    groups, cur = [], []
    for e in events:
        if cur and e[0] - cur[-1][1] > gap:
            groups.append(cur)
            cur = []
        cur.append(e)
    if cur:
        groups.append(cur)
    return groups


def _pitch_track(notes: list, n: int, sr: int, t0: float, glide: float) -> np.ndarray:
    """MIDI pitch per sample: steps at note onsets smoothed by a short glide."""
    tt = tv(n, sr) + t0
    on = np.array([e[0] for e in notes])
    idx = np.clip(np.searchsorted(on, tt, side="right") - 1, 0, len(notes) - 1)
    m = np.array([e[2] for e in notes], float)[idx]
    g = max(3, ns(glide, sr) | 1)
    w = np.hanning(g + 2)[1:-1]
    w /= w.sum()
    mp = np.concatenate([np.full(g, m[0]), m, np.full(g, m[-1])])
    return np.convolve(mp, w, "same")[g:-g]


def flute_phrase(rng, notes: list, sr: int, vib_cents: float = 16.0, breath: float = 0.06,
                 bright: float = 0.5) -> tuple[float, np.ndarray]:
    """One legato flute phrase from (t_on, t_off, midi, vel) events (seconds, absolute).
    Continuous-phase additive tone (8 harmonics, brighter when louder), delayed vibrato,
    tongued attacks with a breathy 'chiff', pitched and broadband breath noise.
    Returns (start_time, mono signal)."""
    t0 = notes[0][0]
    rel = 0.09
    T = notes[-1][1] - t0 + rel
    n = ns(T, sr)
    t = tv(n, sr)
    mt = _pitch_track(notes, n, sr, t0, 0.035)
    amp = np.zeros(n)
    vdep = np.zeros(n)
    chiff = np.zeros(n)
    for i, (a, b, m, v) in enumerate(notes):
        i0 = ns(a - t0, sr)
        i1 = ns((notes[i + 1][0] if i + 1 < len(notes) else b) - t0, sr)
        if i1 <= i0:
            continue
        seg = tv(i1 - i0, sr)
        slur = i > 0 and (a - notes[i - 1][1]) < 0.01 and (b - a) < 0.2
        lo = 0.75 if slur else 0.3
        att = 0.035 if not slur else 0.015
        e = v * (lo + (1 - lo) * (1 - np.exp(-seg / att)))
        e *= 1 + 0.06 * np.exp(-seg / 0.12) * (not slur)
        amp[i0:i1] = e
        vdep[i0:i1] = np.clip((seg - 0.18) / 0.25, 0, 1) * vib_cents * min(1.0, (b - a) / 0.5)
        if not slur:
            k = min(i1 - i0, ns(0.04, sr))
            chiff[i0:i0 + k] += v * np.exp(-tv(k, sr) / 0.012)
    end = ns(notes[-1][1] - t0, sr)
    amp[end:] = amp[max(end - 1, 0)] * np.exp(-tv(n - end, sr) / 0.03)
    amp *= np.clip(1 + 0.04 * lfo_noise(rng, n, sr, 3.0, circular=False), 0.8, 1.2)
    vib = vdep / 1200.0 * np.sin(TAU * rng.uniform(4.9, 5.5) * t + rng.uniform(0, TAU))
    drift = 2.5 / 1200.0 * lfo_noise(rng, n, sr, 1.5, circular=False)
    f = m2f(69) * 2 ** ((mt - 69) / 12 + vib + drift)
    ph = TAU * np.cumsum(f) / sr + rng.uniform(0, TAU)
    H = (1.0, 0.42, 0.2, 0.09, 0.055, 0.032, 0.018, 0.01)
    a_n = amp / (amp.max() + 1e-9)
    y = np.zeros(n)
    for k, h in enumerate(H, start=1):
        if np.max(k * f) > 0.45 * sr:
            break
        hk = h * (1 + (2.2 if k == 2 else 0.0) * chiff / (chiff.max() + 1e-9))
        y += hk * a_n ** (0.5 * bright * (k - 1)) * np.sin(k * ph)
    y *= amp
    nb = rng.standard_normal(n)
    pitched = lp(nb, 350, sr) * np.sin(ph) * 3.0
    broad = sfilt(nb, sr, lambda fr: m_bp(fr, 2800, 0.6))
    y += breath * (pitched + 0.6 * broad) * amp + 0.12 * breath * norm(broad) * chiff
    return t0, y


def flute(rng, events: list, loop: Loop, gain: float = 1.0, pn: float = 0.0, **kw):
    """Renders a flute part (list of (t_on, t_off, midi, vel)) into a Loop."""
    for grp in phrase_groups(events):
        t0, y = flute_phrase(rng, grp, loop.sr, **kw)
        loop.put(t0, y, gain, pn)


@lru_cache(maxsize=None)
def _reed_table(K: int, f_bucket: int, formant: float, tilt: float) -> np.ndarray:
    k = np.arange(1, K + 1)
    fk = k * f_bucket
    amps = k ** -tilt * (1 + 1.6 * np.exp(-0.5 * (np.log2(np.maximum(fk, 1) / formant) / 0.55) ** 2))
    amps[1] *= 1.15
    return G.wavetable(amps, 2048)


def reed_note(rng, midi_note: float, dur: float, vel: float, sr: int, reeds=(-11.0, 0.0, 11.0),
              formant: float = 1700.0, tilt: float = 0.8, att: float = 0.018, rel: float = 0.04,
              low_reed: float = 0.0) -> np.ndarray:
    """Free-reed (accordion) note: detuned reed choir (musette beating) from a band-limited
    wavetable with a grille formant, fast bellows attack, key click."""
    f = m2f(midi_note)
    n = ns(dur + rel + 0.01, sr)
    t = tv(n, sr)
    K = int(min(40, 0.44 * sr / f))
    tab = _reed_table(K, int(f), formant, tilt)
    out = np.zeros(n)
    for c in reeds:
        fq = f * 2 ** ((c + rng.uniform(-1.5, 1.5)) / 1200)
        out += G.wt_play(tab, fq * t + rng.random())
    if low_reed > 0:
        K2 = int(min(40, 0.44 * sr / (f / 2)))
        out += low_reed * G.wt_play(_reed_table(K2, int(f / 2), formant, tilt), f / 2 * t + rng.random())
    a = att * (1.3 - 0.5 * vel)
    e = (1 - np.exp(-t / a)) * (1 + 0.08 * np.exp(-t / 0.05))
    s = ns(dur, sr)
    e[s:] *= np.exp(-(t[s:] - t[s]) / rel)
    y = out * e / len(reeds)
    m = ns(0.006, sr)
    y[:m] += 0.04 * rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.001)
    return y * vel


@lru_cache(maxsize=None)
def _brass_tabs(K: int) -> tuple:
    """Dark / mid / bright band-limited brass wavetables with K harmonics."""
    k = np.arange(1, K + 1)
    return tuple(G.wavetable(k ** -p) for p in (2.3, 1.55, 1.05))


def brass_note(rng, midi_note: float, dur: float, vel: float, sr: int, scoop: float = 30.0,
               vib: float = 10.0, fall: float = 0.0, att: float = 0.03) -> np.ndarray:
    """Brass-like note: dark/mid/bright band-limited wavetables crossfaded by the loudness
    envelope (brightness rises with level), pitch scoop at the attack, delayed vibrato on long
    notes, breathy 'blat', optional fall-off ('caída')."""
    f = m2f(midi_note)
    rel = 0.07
    n = ns(dur + rel, sr)
    t = tv(n, sr)
    tabs = _brass_tabs(int(min(48, 0.44 * sr / f)))
    e = (1 - np.exp(-t / (att * (1.25 - 0.4 * vel)))) * (0.82 + 0.18 * np.exp(-t / 0.09))
    s = ns(dur, sr)
    e[s:] *= np.exp(-(t[s:] - t[s]) / (rel / 3))
    cents = -scoop * np.exp(-t / 0.035)
    if dur > 0.35 and vib > 0:
        cents = cents + vib * np.clip((t - 0.25) / 0.2, 0, 1) * np.sin(TAU * 5.6 * t + rng.uniform(0, TAU))
    if fall > 0:
        cents = cents - fall * 100 * np.clip((t - dur * 0.55) / (dur * 0.45 + rel), 0, 1) ** 2
    fq = f * 2 ** (cents / 1200 + 0.004 * lfo_noise(rng, n, sr, 4.0, circular=False) / 12)
    cyc = np.cumsum(fq) / sr + rng.random()
    b = np.clip(e ** 1.4 * (0.35 + 0.75 * vel), 0, 1)
    y = G.wt_play(tabs[0], cyc) * (1 - b) ** 2 + 2 * G.wt_play(tabs[1], cyc) * b * (1 - b) + G.wt_play(tabs[2], cyc) * b * b
    m = min(n, ns(0.04, sr))
    blat = np.zeros(n)
    blat[:m] = sfilt(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.01), sr, lambda fr: m_bp(fr, 1600, 0.8))
    y = y * e + 0.25 * vel * blat / (peak(blat) + 1e-9)
    return y * vel


def vibes_note(rng, midi_note: float, dur: float, vel: float, sr: int, rel: float = 0.3) -> np.ndarray:
    """Vibraphone bar (soft yarn mallet): partials 1, 3.98, 9.85, damper at note-off."""
    f = m2f(midi_note)
    tau = 3.2 * (262.0 / f) ** 0.6
    T = dur + rel * 4
    n = ns(T, sr)
    t = tv(n, sr)
    y = np.zeros(n)
    for r, a, d in ((1.0, 1.0, 1.0), (3.98, 0.3 * (0.5 + vel), 1 / 3.5), (9.85, 0.06 * (0.3 + vel), 1 / 9), (15.6, 0.02 * vel, 1 / 16)):
        if f * r < 0.45 * sr:
            y += a * np.sin(TAU * f * r * t + rng.uniform(0, 0.3)) * np.exp(-t / (tau * d))
    m = max(2, ns(0.0014 - 0.0006 * vel, sr))
    p = np.sin(np.pi * (np.arange(m) + 0.5) / m)
    y = fftconv(p / p.sum(), y)[:n]
    s = ns(dur, sr)
    y[s:] *= np.exp(-(t[s:] - t[s]) / rel)
    return fades(y, sr, 0, 0.05) * vel


def bass_pluck(rng, midi_note: float, dur: float, vel: float, sr: int, tau1: float = 1.3, pos: float = 0.2,
               bright: float = 0.35, rel: float = 0.06) -> np.ndarray:
    """Plucked bass (upright/electric): inharmonic additive partials with frequency-dependent
    decay, pluck-position comb, slight attack pitch drop, finger thump, note-off damping."""
    f = m2f(midi_note)
    n = ns(dur + rel * 5, sr)
    t = tv(n, sr)
    pb = t + 0.006 * 0.04 * (1 - np.exp(-t / 0.04))
    y = np.zeros(n)
    for k in range(1, 16):
        fk = k * f * math.sqrt(1 + 0.0003 * k * k)
        if fk > 0.42 * sr:
            break
        a = k ** -1.1 * math.exp(-(k - 1) * (0.55 - bright * (0.3 + 0.4 * vel))) * abs(math.sin(math.pi * k * pos))
        y += a * np.sin(TAU * fk * pb + rng.uniform(0, 0.4)) * np.exp(-t / (tau1 / (1 + 0.55 * (k - 1))))
    m = ns(0.04, sr)
    y[:m] += 0.18 * lp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.008), 300, sr) * (0.5 + vel)
    y *= 1 - np.exp(-t / 0.0015)
    s = ns(dur, sr)
    y[s:] *= np.exp(-(t[s:] - t[s]) / rel)
    return fades(y, sr, 0, 0.02) * vel


def berimbau_stroke(rng, sr: int, kind: str, f_open: float, vel: float, dim_ratio: float = 2 ** (1 / 12),
                    wah: float = 0.0) -> np.ndarray:
    """Berimbau: steel wire on a bow struck by a stick, gourd resonator, caxixi shaker.
    kind: 'dom' (open), 'dim' (coin pressed: higher), 'chiado' (coin touching: buzz).
    wah > 0 opens the gourd during the note (the typical 'wow')."""
    dur = 1.4 if kind != "chiado" else 0.25
    f = f_open * (dim_ratio if kind == "dim" else 1.0)
    n = ns(dur, sr)
    s = G.ks_pluck(rng, f, dur + 0.2, sr, 0.9, 0.9985 if kind != "chiado" else 0.95)
    tt = tv(len(s), sr)
    warp = tt + 0.012 * 0.05 * (1 - np.exp(-tt / 0.05))     # tension: starts sharp, settles
    s = np.interp(warp, tt, s)[:n]
    t = tv(n, sr)
    if kind == "chiado":
        buzz = crackle(rng, n, sr, 2500, np.exp(-t / 0.05), 1.0)
        s = 0.5 * norm(s) * np.exp(-t / 0.04) + 0.8 * norm(sfilt(buzz, sr, lambda fr: m_bp(fr, 1800, 0.7)))
    lo, hi = (330.0, 330.0 + 450.0 * wah) if wah > 0 else (420.0, 420.0)

    def mask(fr, tm):
        fc = lo + (hi - lo) * np.clip(tm / 0.3, 0, 1)
        return 0.35 + 1.6 * m_glog(fr, fc, 0.55) + 0.5 * m_glog(fr, fc * 2.1, 0.4)
    y = stft_filter(s, sr, mask, nfft=1024, hop=256)
    y = sfilt(y, sr, lambda fr: m_hp(fr, 70, 2) * m_lp(fr, 6000, 2))
    stick = noise_hit(rng, sr, 0.02, 0.0015, 1500, 8000)
    add(y, 0, 0.25 * norm(stick) * peak(y))
    cax = mk_shaker(5200, 0.7, 0.03, 3000)(rng, sr, 1.0)
    add(y, ns(0.004, sr), 0.18 * cax * peak(y))
    y[-ns(0.05, sr):] *= np.cos(np.linspace(0, np.pi / 2, ns(0.05, sr))) ** 2
    return norm(y) * vel


def cuica(rng, sr: int, f_pts: list, dur: float, vel: float) -> np.ndarray:
    """Cuíca (friction drum): stick-slip tone gliding along f_pts [(t_norm, Hz)], nasal
    membrane formants and rubbing noise. Played slow and low it moans."""
    n = ns(dur, sr)
    t = tv(n, sr)
    f = np.interp(t / dur, [p[0] for p in f_pts], [p[1] for p in f_pts])
    f = f * (1 + 0.012 * lfo_noise(rng, n, sr, 9.0, circular=False))
    ph = TAU * np.cumsum(f) / sr
    src = G.harmonics(ph, f, sr, 0.85, kmax=40)
    src *= np.clip(1 + 0.3 * lfo_noise(rng, n, sr, 45.0, circular=False), 0.2, None)
    rub = sfilt(rng.standard_normal(n), sr, lambda fr: m_bp(fr, 1500, 0.8))
    y = norm(src) + 0.12 * norm(rub)
    y = sfilt(y, sr, lambda fr: m_peak(fr, 850, 1.4, 9) * m_peak(fr, 2300, 2.0, 5) * m_lp(fr, 4200, 2) * m_hp(fr, 160, 2))
    e = env_pts(n, sr, [(0, 0), (0.06 * dur, 1), (0.7 * dur, 0.8), (dur, 0)])
    return norm(y * e) * vel


# =============================================================================
# Loop-safe colour effects
# =============================================================================

def wow_circ(x: np.ndarray, sr: int, cents: float = 2.5, hz: float = 0.45) -> np.ndarray:
    """Tape wow: periodic pitch wobble by a circular variable delay (whole LFO cycles per loop)."""
    n = x.shape[-1]
    L = n / sr
    k = max(1, round(hz * L))
    fr = k / L
    D = (2 ** (cents / 1200) - 1) / (TAU * fr) * sr
    d = D * (1 + np.sin(TAU * k * np.arange(n) / n))
    idx = np.arange(n) - d
    i0 = np.floor(idx).astype(np.int64)
    w = idx - i0
    return x[..., i0 % n] * (1 - w) + x[..., (i0 + 1) % n] * w


def tape(x: np.ndarray, sr: int, lp_hz: float = 9000.0, hp_hz: float = 35.0, drive: float = 1.3) -> np.ndarray:
    """Old-record colour: circular band-limit and gentle saturation (peak-relative)."""
    y = sfilt(x, sr, lambda f: m_lp(f, lp_hz, 2) * m_hp(f, hp_hz, 2), circular=True)
    pk = peak(y)
    return sat(y / pk, drive) * pk


def stereo(x: np.ndarray) -> np.ndarray:
    return x if np.ndim(x) == 2 else np.stack([x, x])


# =============================================================================
# Music helpers
# =============================================================================

def balance(stems: list, sr: int) -> np.ndarray:
    """Mix stems by loudness: each (signal, target LUFS, pan) is scaled so its own gated
    loudness equals the target, then panned (mono) and summed. Returns stereo."""
    out = None
    for x, lu, pn in stems:
        x = np.asarray(x, float)
        if not np.any(x):
            continue
        st = x if x.ndim == 2 else pan(pn)[:, None] * x[None, :]
        g = dbg(lu - lufs_integrated(st, sr))
        out = st * g if out is None else out + st * g
    return out


def bars_chords(spec: list, beats_per_bar: int = 2) -> list[list[tuple[int, str]]]:
    """['Am', 'Dm7|G7', ...] -> per bar [(beat, chord), ...]; a '|' splits the bar evenly."""
    out = []
    for b in spec:
        parts = b.split("|")
        out.append([(i * (beats_per_bar // len(parts)), p) for i, p in enumerate(parts)])
    return out


def chord_at(chords: list, bar: int, beat: float) -> str:
    cur = chords[bar % len(chords)][0][1]
    for b, c in chords[bar % len(chords)]:
        if beat >= b:
            cur = c
    return cur


def scale_run(target: int, steps: int, scale_pcs: list, descending: bool = True, approach: bool = True) -> list[int]:
    """Bass run (baixaria) of `steps` notes that lands on `target` on the next downbeat,
    moving by scale steps, with a chromatic approach tone at the end."""
    pcs = sorted(set(p % 12 for p in scale_pcs))
    notes = []
    cur = target
    for i in range(steps):
        if i == 0 and approach:
            cur = target + (1 if descending else -1)
            if cur % 12 in pcs and descending:
                cur = target + 2 if (target + 2) % 12 in pcs else target + 1
        else:
            cur = cur + (1 if descending else -1)
            while cur % 12 not in pcs:
                cur += 1 if descending else -1
        notes.append(cur)
    return notes[::-1]


def melody_events(groove: Groove, s: list, bar0: int, steps_per_bar: int, vel: float = 0.8,
                  accent_high: bool = True, legato: float = 0.92, jit: float = 1.6) -> list:
    """Sequence (from seq()) placed at bar0 -> (t_on, t_off, midi, vel) events with feel."""
    ev = []
    base = bar0 * steps_per_bar
    for st, d, m in s:
        if m is None:
            continue
        a = groove.t(base + st, jit)
        b = groove.t(base + st + d, 0) - (1 - legato) * groove.s16 * min(d, 2)
        v = vel * (1 + (0.15 * (m - 76) / 12 if accent_high else 0.0))
        ev.append((a, max(b, a + 0.05), m, groove.vel(v, 0.05)))
    return ev


def mandolin(rng, loop: Loop, groove: Groove, events: list, bank: PluckBank, gain: float = 1.0):
    """Bandolim: double course; notes of three sixteenths or more are tremolo-picked."""
    for a, b, m, v in events:
        d = b - a
        if d >= 2.6 * groove.s16:
            k = max(2, int(round(d / (groove.s16 / 2))))
            for i in range(k):
                tt = a + i * d / k
                cres = 0.75 + 0.25 * math.sin(math.pi * (i + 0.5) / k)
                vv = v * cres * (0.85 if i % 2 else 1.0)
                for det in (-0.025, 0.025):
                    s = bank.get(m + det, round(d / k + 0.08, 2), 0.03)
                    loop.put(tt + rng.uniform(0, 0.003), s * vv * 0.6, gain)
        else:
            for det in (-0.025, 0.025):
                loop.put(a + rng.uniform(0, 0.003), bank.get(m + det, round(d + 0.05, 2), 0.04) * v * 0.6, gain)


# =============================================================================
# MUSIC: br_samba  (samba, A minor, 98 bpm, 64 bars of 2/4)
# =============================================================================

SAMBA_A = "Am Am/G F#m7b5 F7M E7 E7 Am E7b9 Am A7 Dm G7 C7M F7M Bm7b5 E7b9".split()
SAMBA_B = "C7M A7 Dm7 G7 Em7 A7 Dm7 G7 C7M C7 F7M Fm6 Em7 A7 Dm7|G7 E7".split()

SAMBA_MEL_A = seq("""
r:2 E5:2 A5:2 B5:1 C6:5 B5:2 A5:2 | r:1 A5:1 C6:2 B5:1 A5:2 F#5:1 | E5:3 F5:1 A5:2 C6:2 |
B5:3 G#5:1 r:1 E5:1 F5:1 G#5:1 | B5:1 D6:3 C6:1 B5:1 G#5:2 | A5:6 r:2 | r:2 E5:1 G#5:1 B5:2 D6:2 |
C6:3 B5:1 A5:2 E5:2 | C#6:3 B5:1 A5:1 G5:3 | F5:3 A5:1 D6:4 | r:1 D6:1 B5:2 G5:2 F5:2 |
E5:3 G5:1 B5:4 | A5:3 G5:1 F5:1 E5:3 | D5:2 F5:2 A5:3 G#5:1 | B5:1 A5:1 G#5:1 F5:1 E5:2 r:2
""")
SAMBA_MEL_A2 = seq("""
r:4 A4:1 C5:1 E5:1 A5:1 | G5:3 E5:1 C5:2 A4:2 | r:1 F#4:1 A4:1 C5:1 E5:2 D5:1 C5:1 | A4:3 C5:1 E5:4 |
D5:1 C5:1 B4:1 A4:1 G#4:2 B4:2 | E5:2 G#5:1 B5:1 D6:3 C6:1 | B5:1 A5:5 r:2 | G#5:1 E5:1 D5:1 B4:1 G#4:2 E4:2 |
A4:2 C5:2 E5:2 A5:2 | G5:3 E5:1 C#5:2 A4:2 | D5:3 F5:1 A5:3 G5:1 | F5:2 D5:2 B4:2 G4:2 |
C5:1 E5:1 G5:1 B5:5 | A5:2 F5:1 C5:1 E5:4 | r:1 F5:1 D5:1 B4:1 A4:2 G#4:2 | B4:1 D5:1 F5:1 G#5:1 B5:2 E5:2
""")
SAMBA_MEL_B = seq("""
r:2 G5:1 A5:1 B5:3 C6:1 | C#6:3 A5:1 E5:2 G5:2 | F5:3 E5:1 D5:2 F5:1 A5:1 | C6:3 B5:1 G5:2 F5:2 |
E5:3 G5:1 B5:3 A5:1 | G5:2 E5:1 C#5:1 E5:2 G5:2 | F5:6 E5:1 F5:1 | G5:2 F5:1 D5:1 B4:2 r:2 |
r:2 E5:1 G5:1 C6:3 B5:1 | A#5:3 G5:1 E5:2 C5:2 | A5:3 C6:1 E6:4 | D6:3 C6:1 G#5:2 F5:2 |
G5:3 E5:1 B5:4 | A5:2 G5:1 E5:1 C#5:2 A4:2 | D5:2 A5:2 G5:1 F5:1 D5:1 B4:1 | G#4:2 B4:1 D5:1 E5:4
""")
TELECOTECO = (0, 2, 4, 5, 7, 9, 11, 12, 14)
TELE_VEL = {0: 0.95, 2: 0.6, 4: 0.7, 5: 0.85, 7: 0.75, 9: 0.65, 11: 0.75, 12: 0.85, 14: 0.7}
A_MINOR_H = [9, 11, 0, 2, 4, 5, 8]
C_MAJOR = [0, 2, 4, 5, 7, 9, 11]


def br_samba(rng):
    sr = SR_MUS
    bpm, bars, spb = 98.0, 64, 8
    gv = Groove(bpm, rng, micro=(0.0, 0.012, -0.018, -0.045), jitter_ms=4.0)
    L = bars * spb * gv.s16
    chords = bars_chords(SAMBA_A * 2 + SAMBA_B + SAMBA_A)
    kit = Kit(rng, sr)
    st = {k: Loop(L, sr, 1) for k in ("surdo1", "surdo2", "pandeiro", "ganza", "tamborim", "caixa", "agogo",
                                       "repique", "cavaco", "violao", "violao6", "flute", "bandolim")}

    def hit(stem, name, maker, step, vel, jit=1.0, gain=1.0):
        st[stem].put(gv.t(step, jit), kit.hit(name, gv.vel(vel), maker), gain)

    breque = {55}
    for bar in range(bars):
        sec = bar // 16
        s0 = bar * spb
        last = bar % 16 == 15
        if bar in breque:
            for stem, name, mk, v in (("surdo1", "s1o", mk_surdo(55.0), 1.0), ("surdo2", "s2o", mk_surdo(73.4), 0.8),
                                      ("tamborim", "tam", mk_tamborim(), 0.95), ("pandeiro", "pslap", mk_pandeiro("slap"), 0.9),
                                      ("caixa", "cxr", mk_caixa(True), 0.9)):
                hit(stem, name, mk, s0 + 4, v, 0.3)
            continue
        # surdos: primeira accents beat 2 (muted touch on beat 1), segunda answers on beat 1
        hit("surdo1", "s1m", mk_surdo(55.0, False), s0, 0.42)
        hit("surdo1", "s1o", mk_surdo(55.0), s0 + 4, 1.0)
        hit("surdo2", "s2o", mk_surdo(73.4), s0, 0.72)
        if sec in (1, 2) and bar % 2 == 1:
            hit("surdo2", "s2m", mk_surdo(73.4, False), s0 + 3, 0.38)
            hit("surdo2", "s2o", mk_surdo(73.4), s0 + 6, 0.5)
        if sec == 2 and bar % 4 == 3:
            hit("surdo1", "s1m", mk_surdo(55.0, False), s0 + 7, 0.35)
        # pandeiro: thumb-tip-heel-tip with the open bass on beat 2
        pat = [("thumb", 0.65), ("tip", 0.4), ("heel", 0.5), ("tip", 0.82),
               ("open", 0.72), ("tip", 0.42), ("heel", 0.5), ("tip", 0.9)]
        for i, (k, v) in enumerate(pat):
            if k == "heel" and i == 2 and bar % 4 == 3:
                k, v = "slap", 0.7
            hit("pandeiro", "p" + k, mk_pandeiro(k), s0 + i, v)
        # ganzá: steady sixteenths, accent on the fourth
        gscale = 0.75 if sec == 0 else 1.0
        for i in range(spb):
            hit("ganza", "gz" + ("a" if i % 2 else "b"), mk_shaker(6200 if i % 2 else 5400), s0 + i,
                (0.55, 0.32, 0.5, 0.9)[i % 4] * gscale, 0.6)
        # tamborim: telecoteco (two-bar cycle); B section runs 'carreteiro' sixteenths
        cyc = (bar % 2) * spb
        tg = 0.65 if sec == 0 else 0.85
        for i in range(spb):
            p = cyc + i
            if last and i >= 4:
                hit("tamborim", "tam", mk_tamborim(), s0 + i, (0.5 + 0.12 * (i - 4)) * tg)
            elif p in TELE_VEL:
                hit("tamborim", "tam", mk_tamborim(), s0 + i, TELE_VEL[p] * tg)
            elif sec == 2:
                hit("tamborim", "tamm", mk_tamborim(True), s0 + i, 0.28 * tg, 0.7)
        # caixa in A' and B
        if sec in (1, 2) or (sec == 3 and bar % 16 >= 8):
            for i in range(spb):
                hit("caixa", "cx", mk_caixa(), s0 + i, (0.7, 0.25, 0.4, 0.55)[i % 4])
        # agogô in B
        if sec == 2:
            for p, hi_ in ((0, 1), (2, 0), (4, 1), (5, 1), (7, 0), (9, 1), (11, 0), (12, 1), (14, 0)):
                if cyc <= p < cyc + spb:
                    hit("agogo", "agH" if hi_ else "agL", mk_agogo(1046.5 if hi_ else 784.0), s0 + p - cyc, 0.6 if hi_ else 0.5)
        # repique call into the next section / loop start
        if bar in (31, 63):
            for i, v in ((0, 0.5), (1, 0.6), (2, 0.7), (3, 0.8), (4, 1.0), (6, 1.0)):
                hit("repique", "rqr" if i >= 4 else "rq", mk_repique(i >= 4), s0 + i, v, 0.5)

    # cavaquinho: sixteenth strumming, open chords on the telecoteco, muted chops between
    cav = PluckBank(rng, sr, 0.8, 0.9955)
    prev = None
    for bar in range(bars):
        if bar in breque:
            c = chord_at(chords, bar, 0)
            v = voicing_for_strings(c.split("/")[0], (62, 67, 71, 74), prev)
            s, _ = strum(cav, v, 0.5, 0.9, True, 0.006, rng)
            st["cavaco"].put(gv.t(bar * spb + 4, 0.3), s)
            continue
        for i in range(spb):
            step = bar * spb + i
            beat = i // 4
            nxt_bar = bar + 1 if i == spb - 1 else bar
            c = chord_at(chords, nxt_bar, 0 if i == spb - 1 else beat)
            v = voicing_for_strings(c.split("/")[0], (62, 67, 71, 74), prev)
            prev = v
            p = (bar % 2) * spb + i
            open_ = p in TELE_VEL
            vel = (TELE_VEL[p] * 0.85) if open_ else 0.3
            s, _ = strum(cav, v, 2.2 * gv.s16, gv.vel(vel), i % 2 == 0, 0.007 if i % 2 == 0 else 0.005, rng, muted=not open_)
            st["cavaco"].put(gv.t(step, 1.3), s)

    # 7-string guitar: bass on beats with anticipations, baixarias closing each four-bar phrase
    vio = PluckBank(rng, sr, 0.35, 0.997)
    for bar in range(bars):
        sec = bar // 16
        scale = C_MAJOR if sec == 2 else A_MINOR_H
        c = chord_at(chords, bar, 0)
        root, bass, iv = chord(c)
        nroot, nbass, _ = chord(chord_at(chords, bar + 1, 0))
        b0 = near(bass, 41)
        fifth = near((root + iv[1]) % 12, b0 - 5) if len(iv) > 1 else b0 - 5
        s0 = bar * spb
        if bar in breque:
            run = scale_run(near(nbass, 41), 4, scale, descending=bar % 2 == 0)
            for i, m in enumerate(run):
                st["violao"].put(gv.t(s0 + 4 + i, 0.8), vio.get(m, 0.18, 0.05) * gv.vel(0.85))
            continue
        if bar % 4 == 3 and bar not in (63,):
            run = scale_run(near(nbass, 41), 8, scale, descending=(bar // 4) % 2 == 0)
            for i, m in enumerate(run):
                st["violao"].put(gv.t(s0 + i, 1.0), vio.get(m, 0.17, 0.05) * gv.vel(0.7 + 0.04 * i))
            continue
        st["violao"].put(gv.t(s0, 1.0), vio.get(b0, 0.28, 0.05) * gv.vel(0.7))
        st["violao"].put(gv.t(s0 + 3, 1.0), vio.get(fifth, 0.12, 0.04) * gv.vel(0.45))
        st["violao"].put(gv.t(s0 + 4, 1.0), vio.get(b0, 0.4, 0.06) * gv.vel(0.88))
        if (nroot, nbass) != (root, bass):
            st["violao"].put(gv.t(s0 + 7, 1.0), vio.get(near(nbass, 41), 0.3, 0.06) * gv.vel(0.65))
        elif bar % 2 == 1:
            st["violao"].put(gv.t(s0 + 6, 1.0), vio.get(fifth, 0.2, 0.05) * gv.vel(0.5))

    # 6-string violão: soft chord pinches on the 'e' and 'a' of each beat (mid-register body)
    gtr = PluckBank(rng, sr, 0.3, 0.996)
    prev6 = None
    for bar in range(bars):
        if bar in breque:
            continue
        for i, v in ((1, 0.42), (3, 0.6), (5, 0.42), (7, 0.66)):
            c = chord_at(chords, bar, i // 4).split("/")[0]
            vo = voicing_for_strings(c, (50, 55, 59, 64), prev6)
            prev6 = vo
            s, _ = strum(gtr, vo[1:], 0.16, gv.vel(v), True, 0.004, rng)
            st["violao6"].put(gv.t(bar * spb + i, 1.2), s)

    # melody: flute (A, B, A''), bandolim answers in A' and doubles the flute low in A''
    ev = (melody_events(gv, SAMBA_MEL_A, 0, spb, 0.78) + melody_events(gv, SAMBA_MEL_B, 32, spb, 0.8)
          + melody_events(gv, SAMBA_MEL_A, 48, spb, 0.74))
    flute(rng, ev, st["flute"], 1.0, vib_cents=18.0, breath=0.07, bright=0.55)
    mb = PluckBank(rng, sr, 0.85, 0.9965, variants=2)
    mandolin(rng, st["bandolim"], gv, melody_events(gv, SAMBA_MEL_A2, 16, spb, 0.8, jit=1.2), mb)
    low = [(st_, d, m - 12 if m else None) for st_, d, m in SAMBA_MEL_A[seq_index(SAMBA_MEL_A, 64):]]
    mandolin(rng, st["bandolim"], gv, melody_events(gv, low, 48, spb, 0.6, jit=1.2), mb)

    cav_s = sfilt(st["cavaco"].buf, sr, lambda f: m_hp(f, 220, 2) * m_peak(f, 560, 1.2, 3) * m_peak(f, 2600, 1.0, 2.5), circular=True)
    vio_s = sfilt(st["violao"].buf, sr, lambda f: m_hp(f, 45, 2) * m_peak(f, 110, 1.0, 2) * m_lp(f, 5000, 2), circular=True)
    v6_s = sfilt(st["violao6"].buf, sr, lambda f: m_hp(f, 120, 2) * m_lp(f, 4500, 2), circular=True)
    mix = balance([
        (st["surdo1"].buf, -27.0, 0.0), (st["surdo2"].buf, -30.0, 0.15), (st["pandeiro"].buf, -27.0, -0.3),
        (st["ganza"].buf, -33.0, 0.45), (st["tamborim"].buf, -30.0, 0.35), (st["caixa"].buf, -33.5, -0.15),
        (st["agogo"].buf, -33.0, 0.55), (st["repique"].buf, -29.0, -0.4),
        (cav_s, -25.5, 0.3), (vio_s, -24.0, -0.2), (v6_s, -27.0, -0.35),
        (st["flute"].buf, -21.5, 0.05), (st["bandolim"].buf, -23.0, -0.1),
    ], sr)
    mix = G.music_reverb(rng, mix, sr, 1.7, 0.2)
    mix = tape(mix, sr, 8500.0, 30.0, 1.15)
    return wow_circ(mix, sr, 2.2, 0.4)



def seq_index(s: list, step: int) -> int:
    """Index of the first sequence entry starting at or after `step`."""
    for i, e in enumerate(s):
        if e[0] >= step:
            return i
    return len(s)


def close_voicing(sym: str, lo: int) -> list[int]:
    """Close-position chord (root, third, fifth, seventh...) with every note in [lo, lo + 12)."""
    root, _, iv = chord(sym)
    pcs = [root] + [(root + i) % 12 for i in iv if i < 12]
    return sorted(lo + ((pc - lo) % 12) for pc in dict.fromkeys(pcs))


def ornament(events: list, rng, prob: float, scale_pcs: list, grace: float = 0.03) -> list:
    """Adds accordion-style grace notes (a scale step below) before some longer notes."""
    out = []
    for a, b, m, v in events:
        if b - a > 0.3 and rng.random() < prob:
            g = m - 1
            while g % 12 not in scale_pcs:
                g -= 1
            out.append((a - grace, a, g, v * 0.8))
        out.append((a, b, m, v))
    return out


# =============================================================================
# MUSIC: br_forro  (baião, G Mixolydian with Lydian #4, 108 bpm, 72 bars of 2/4)
# =============================================================================

FORRO_INTRO_CH = "G7 G7 G7 G7 F F G7 G7".split()
FORRO_A_CH = "G7 G7 G7 G7 C7 C7 G7 G7 F F G7 G7 Am7 D7 G7 G7".split()
FORRO_B_CH = "Em Em B7 B7 Em Em A7 A7 C C G G D7 D7 G7 G7".split()
FORRO_INTRO = seq("""
G5:1 A5:1 B5:1 C#6:1 D6:2 B5:2 | D6:1 E6:1 F6:2 E6:1 D6:1 B5:2 | G5:1 A5:1 B5:1 C#6:1 D6:2 F6:2 |
E6:3 D6:1 B5:2 G5:2 | A5:1 C6:1 F6:2 E6:1 C6:1 A5:2 | G5:3 A5:1 C6:2 A5:2 | B5:3 A5:1 G5:1 F5:1 D5:2 | G5:4 r:4
""")
FORRO_A = seq("""
D5:3 G5:1 B5:2 A5:2 | G5:3 F5:1 G5:4 | D5:3 G5:1 B5:2 C#6:2 | D6:3 B5:1 A5:2 G5:2 |
G5:3 A#5:1 A5:2 G5:2 | E5:3 G5:1 C5:4 | D5:3 B4:1 D5:2 F5:2 | G5:6 r:2 |
A5:3 C6:1 A5:2 F5:2 | G5:3 A5:1 C6:4 | B5:3 D6:1 C#6:2 B5:2 | A5:3 G5:1 F5:2 D5:2 |
E5:3 G5:1 C6:2 B5:2 | A5:3 F#5:1 D5:2 C6:2 | B5:3 A5:1 G5:1 F5:1 D5:2 | G5:4 r:4
""")
FORRO_A2_END = seq("B5:2 D6:2 F6:2 E6:1 D6:1 | G6:4 r:4")
FORRO_B = seq("""
B4:3 E5:1 G5:2 F#5:2 | E5:3 D5:1 E5:4 | D#5:3 F#5:1 A5:2 G5:2 | F#5:6 r:2 |
G5:3 A5:1 B5:2 E6:2 | D6:3 C#6:1 B5:4 | A5:3 G5:1 E5:2 C#5:2 | E5:6 r:2 |
G5:3 E5:1 G5:2 C6:2 | B5:3 A5:1 G5:4 | D6:3 B5:1 G5:2 A5:2 | B5:6 r:2 |
A5:3 C6:1 F#5:2 A5:2 | D6:3 C6:1 A5:2 F#5:2 | G5:3 F5:1 D5:2 B4:2 | D5:2 F5:2 G5:2 r:2
""")
G_MIXO = [7, 9, 11, 0, 1, 2, 4, 5]          # G A B C C# D E F (C# = Lydian colour)


def br_forro(rng):
    sr = SR_MUS
    bpm, spb = 108.0, 8
    gv = Groove(bpm, rng, micro=(0.0, 0.008, -0.012, -0.02), jitter_ms=4.0)
    plan = [("intro", 0, 8), ("A", 8, 16), ("A2", 24, 16), ("B", 40, 16), ("A3", 56, 16)]
    bars = 72
    L = bars * spb * gv.s16
    chords = bars_chords(FORRO_INTRO_CH + FORRO_A_CH * 2 + FORRO_B_CH + FORRO_A_CH)
    kit = Kit(rng, sr)
    st = {k: Loop(L, sr, 1) for k in ("zab", "bac", "tri", "rh", "lh", "bass")}

    def hit(stem, name, maker, step, vel, jit=1.0):
        st[stem].put(gv.t(step, jit), kit.hit(name, gv.vel(vel), maker))

    for bar in range(bars):
        s0 = bar * spb
        intro = bar < 8
        # triângulo: closed-closed-OPEN-closed in every beat
        for i in range(spb):
            op = i % 4 == 2
            hit("tri", "trio" if op else "tric", mk_triangle(op), s0 + i, (0.5, 0.33, 0.85, 0.45)[i % 4], 0.7)
        if intro and bar < 4:
            continue
        # zabumba: maceta on 1 and the 'a' of 1, muted on 2; bacalhau on the off-beats
        hit("zab", "zb", mk_zabumba("bass"), s0, 1.0)
        hit("zab", "zb", mk_zabumba("bass"), s0 + 3, 0.72)
        hit("zab", "zm", mk_zabumba("mute"), s0 + 4, 0.45)
        if bar % 4 == 3:
            hit("zab", "zb", mk_zabumba("bass"), s0 + 6, 0.6)
        for i, v in ((2, 0.6), (6, 0.78), (7, 0.38)):
            hit("bac", "zbac", mk_zabumba("bacalhau"), s0 + i, v)
        if bar % 16 == 15 or bar == 7:      # little fill into the next section
            for i, v in ((5, 0.5), (6, 0.65), (7, 0.8)):
                hit("bac", "zbac", mk_zabumba("bacalhau"), s0 + i, v)

    # accordion left hand: bass buttons on 1 and the 'a' of 1, chord buttons on 2 and its '&'
    for bar in range(bars):
        if bar < 4:
            continue
        s0 = bar * spb
        c = chord_at(chords, bar, 0)
        root, _, iv = chord(c)
        b = near(root, 45)
        fifth = b + 7 if b + 7 <= 52 else b - 5
        vo = close_voicing(c, 55)
        for step, m, v, d in ((0, b, 0.9, 0.24), (3, fifth, 0.7, 0.14)):
            y = reed_note(rng, m, d, gv.vel(v), sr, reeds=(-4.0, 4.0), formant=900, tilt=0.9, low_reed=0.7)
            st["lh"].put(gv.t(s0 + step), y)
            st["bass"].put(gv.t(s0 + step, 0.5), bass_pluck(rng, m - 12, d + 0.05, gv.vel(v), sr, 1.0, 0.25, 0.3))
        for step, v in ((4, 0.75), (6, 0.6)):
            for m in vo:
                st["lh"].put(gv.t(s0 + step, 0.6), reed_note(rng, m, 0.11, gv.vel(v) * 0.55, sr, reeds=(-4.0, 4.0),
                                                           formant=1200, tilt=0.95))

    # accordion right hand (musette reeds): intro riff, A, A (ornamented, new ending), B, A in octaves
    def acc_events(s, bar0, vel):
        ev = []
        for a, b, m, v in melody_events(gv, s, bar0, spb, vel, accent_high=False, jit=1.0):
            short = (b - a) < 2.2 * gv.s16
            ev.append((a, a + (b - a) * (0.78 if short else 0.95), m, v))
        return ev
    rh = acc_events(FORRO_INTRO, 0, 0.8) + acc_events(FORRO_A, 8, 0.78)
    a2 = FORRO_A[:seq_index(FORRO_A, 112)] + [(e[0] + 112, e[1], e[2]) for e in FORRO_A2_END]
    rh += ornament(acc_events(a2, 24, 0.8), rng, 0.5, G_MIXO)
    rh += acc_events(FORRO_B, 40, 0.75)
    a3 = acc_events(FORRO_A, 56, 0.8)
    rh += ornament(a3, rng, 0.35, G_MIXO) + [(a, b, m - 12, v * 0.7) for a, b, m, v in a3]
    for a, b, m, v in rh:
        st["rh"].put(a, reed_note(rng, m, b - a, v, sr, formant=1800, tilt=0.75))
    n = st["rh"].n
    tt = tv(n, sr)
    bellows = 1 + 0.05 * plfo(n, sr, 1 / (8 * spb * gv.s16)) + 0.03 * plfo(n, sr, 0.37)
    for k in range(bars // 2):                       # bellows reversal every two bars
        c0 = int(round(k * 2 * spb * gv.s16 * sr))
        w = ns(0.06, sr)
        idx = (c0 + np.arange(-w, w)) % n
        bellows[idx] *= 1 - 0.12 * np.cos(np.linspace(-np.pi / 2, np.pi / 2, 2 * w)) ** 2
    rh_s = sfilt(st["rh"].buf * bellows, sr, lambda f: m_hp(f, 150, 2) * m_peak(f, 2600, 1.0, 2) * m_lp(f, 7500, 2), circular=True)
    lh_s = sfilt(st["lh"].buf, sr, lambda f: m_hp(f, 60, 2) * m_lp(f, 3500, 2), circular=True)
    mix = balance([
        (st["zab"].buf, -26.0, 0.0), (st["bac"].buf, -30.5, 0.15), (st["tri"].buf, -30.5, 0.4),
        (rh_s, -21.0, -0.1), (lh_s, -27.5, -0.25), (st["bass"].buf, -29.0, 0.0),
    ], sr)
    mix = G.music_reverb(rng, mix, sr, 1.4, 0.17)
    mix = tape(mix, sr, 8000.0, 30.0, 1.2)
    return wow_circ(mix, sr, 2.6, 0.35)



# =============================================================================
# MUSIC: br_bossa  (bossa nova, D major, 120 bpm, 40 bars of 4/4)
# =============================================================================

BOSSA_CH = ("G7M F#m7 Em7 A7(13)|A7b9 "                                                  # intro
            "D7M(9) G7(13) F#m7 B7b9 Em7(9) A7(13) Am7|D7(9) G7M|Gm6 "                     # A
            "F#m7 B7(b13) Em7(9) Bb7(#11) Em7 A7b9 D7M(9) Em7|A7 "                         # A'
            "G7M(9) Gm6 F#m7 Fdim7 Em7(9) Eb7(#11) D7M(9) Em7|A7b9 "                       # B
            "D7M(9) G7(13) F#m7 B7b9 Em7(9) A7(13) Am7|D7(9) G7M|Gm6 "                     # A''
            "F#m7 B7b9 Em7|A7(13) D7M(9)|D7(9)").split()                                   # outro
BOSSA_VOICE = {   # nylon-guitar voicings: (thumb bass, finger notes)
    "D7M(9)": (50, (54, 61, 64)), "G7(13)": (43, (53, 59, 64)), "F#m7": (42, (52, 57, 61)),
    "B7b9": (47, (51, 57, 60)), "Em7(9)": (40, (55, 62, 66)), "A7(13)": (45, (55, 61, 66)),
    "A7b9": (45, (55, 61, 70)), "Am7": (45, (52, 55, 60)), "D7(9)": (50, (54, 60, 64)),
    "G7M": (43, (54, 59, 62)), "Gm6": (43, (52, 58, 62)), "B7(b13)": (47, (57, 63, 67)),
    "Bb7(#11)": (46, (56, 62, 64)), "Em7": (40, (50, 55, 59)), "Fdim7": (41, (50, 56, 59)),
    "Eb7(#11)": (51, (61, 67, 69)), "A7": (45, (55, 61, 64)), "G7M(9)": (43, (54, 57, 59)),
}
BOSSA_A = seq("""
r:2 A4:2 C#5:2 E5:6 F#5:2 E5:2 | E5:6 D5:2 B4:4 F5:4 | E5:6 C#5:2 A4:8 | r:2 D#5:2 F#5:2 A5:4 C6:6 |
B5:6 A5:2 G5:4 F#5:4 | F#5:6 E5:2 C#5:4 G5:4 | G5:4 E5:4 F#5:4 E5:4 | D5:8 E5:4 A#4:4
""")
BOSSA_A2 = seq("""
r:4 A5:2 G#5:2 F#5:2 E5:6 | D#5:6 G5:2 F#5:8 | r:2 G4:2 B4:2 D5:4 F#5:6 | E5:6 D5:2 G#4:8 |
G4:4 B4:4 D5:4 E5:4 | G5:6 A#4:2 C#5:4 E5:4 | F#5:12 r:4 | r:4 G5:2 F#5:2 E5:4 C#5:4
""")
BOSSA_B = seq("""
B4:2 D5:2 F#5:2 A5:10 | G5:6 E5:2 A#4:8 | A4:2 C#5:2 E5:2 A5:6 F#5:4 | F5:6 D5:2 B4:4 G#4:4 |
G4:2 B4:2 D5:2 F#5:10 | G5:6 F5:2 C#5:8 | C#5:4 E5:4 F#5:8 | G5:4 E5:4 A#4:4 C#5:4
""")
BOSSA_OUT = seq("C#6:4 A5:4 E5:8 | D#5:4 F#5:4 C6:8 | B5:4 G5:4 F#5:4 E5:4 | D5:8 r:8")
BOSSA_CLAVE = (0, 3, 6, 10, 13)


def br_bossa(rng):
    sr = SR_MUS
    bpm, spb, bars = 120.0, 16, 40
    gv = Groove(bpm, rng, micro=(0.0, 0.004, 0.0, 0.006), jitter_ms=5.0)
    L = bars * spb * gv.s16
    chords = bars_chords(BOSSA_CH, 4)
    assert len(chords) == bars
    kit = Kit(rng, sr)
    st = {k: Loop(L, sr, 1) for k in ("gtr", "bass", "brush", "rim", "kick", "hat", "vibes")}
    pads = Loop(L, sr, 2)

    def hit(stem, name, maker, step, vel, jit=1.0):
        st[stem].put(gv.t(step, jit), kit.hit(name, gv.vel(vel), maker))

    gb = PluckBank(rng, sr, 0.28, 0.9968, variants=3)
    for bar in range(bars):
        s0 = bar * spb
        for i in range(spb):                                        # brushes: soft swirl + taps on 2 and 4
            hit("brush", "bsw", mk_brush("swish"), s0 + i, (0.32, 0.18, 0.26, 0.2)[i % 4] * (1.25 if i in (4, 12) else 1.0), 0.8)
        for i in (4, 12):
            hit("brush", "btap", mk_brush("tap"), s0 + i, 0.5)
        if bar >= 4:
            for i in BOSSA_CLAVE:
                hit("rim", "rim", mk_rimclick(), s0 + i, 0.55 if i else 0.65)
        for i, v in ((0, 0.75), (6, 0.35), (8, 0.6), (14, 0.35)):
            hit("kick", "kick", mk_kick_soft(), s0 + i, v)
        for i in (4, 12):
            hit("hat", "hat", mk_hat_foot(), s0 + i, 0.32)
        # guitar: thumb on 1 and 3, finger pinches on the bossa pattern, anticipating chord changes
        fingers = BOSSA_CLAVE if bar % 2 == 0 else (2, 6, 10, 12)
        events = [(0, "thumb"), (8, "thumb")] + [(i, "pinch") for i in fingers]
        ch_here = chords[bar]
        nxt = chords[(bar + 1) % bars][0][1]
        if nxt != ch_here[-1][1]:
            events.append((15, "antic"))
        for i, kind in sorted(events):
            beat = i // 4
            c = nxt if kind == "antic" else chord_at(chords, bar, beat)
            bass, upper = BOSSA_VOICE[c]
            if kind == "thumb":
                m = bass if (i == 0 or len(ch_here) > 1) else (bass + 7 if bass + 7 <= 52 else bass - 5)
                st["gtr"].put(gv.t(s0 + i), gb.get(m, 0.9, 0.08) * gv.vel(0.62))
            else:
                d = (3 if kind == "pinch" else 2) * gv.s16 + 0.05
                s, _ = strum(gb, list(upper), d, gv.vel(0.55 if kind == "pinch" else 0.5), True, 0.0035, rng)
                st["gtr"].put(gv.t(s0 + i), s)
        # upright bass: root (dotted quarter), fifth on the '&' of 2, fifth on 3, pickup
        roots = []
        for b_, c in ch_here:
            r, _, iv = chord(c)
            roots.append((b_ * 4, near(r, 38), iv))
        if len(roots) == 1:
            (_, r, iv) = roots[0]
            f5 = r + (6 if 6 in iv else 7)
            f5 = f5 - 12 if f5 > 45 else f5
            nr = near(chord(nxt)[0], 38)
            line = ((0, r, 5.6), (6, f5, 1.7), (8, f5, 5.6), (14, nr - 1 if nr - 1 >= 28 else nr + 1, 1.7))
        else:
            (_, r1, iv1), (_, r2, iv2) = roots
            f1 = r1 + 7 if r1 + 7 <= 45 else r1 - 5
            line = ((0, r1, 5.6), (6, f1, 1.7), (8, r2, 5.6), (14, r2 + 7 if r2 + 7 <= 45 else r2 - 5, 1.7))
        for i, m, d in line:
            st["bass"].put(gv.t(s0 + i, 0.8), bass_pluck(rng, m, d * gv.s16, gv.vel(0.8 if i in (0, 8) else 0.6), sr,
                                                          1.5, 0.22, 0.25, 0.07))
        # night pad: the guitar's upper voicing, very soft, slow attack
        for b_, c in ch_here:
            span = (spb - b_ * 4) if len(ch_here) == 1 or b_ else 8
            for m in BOSSA_VOICE[c][1]:
                pads.put(gv.t(s0 + b_ * 4, 0), G.pad_note(rng, m2f(m), span * gv.s16, sr, att=0.9, rel=1.2, bright=0.12,
                                                          voices=2, det=5), 0.5)
    mel = (melody_events(gv, BOSSA_A, 4, spb, 0.62, jit=2.0) + melody_events(gv, BOSSA_A2, 12, spb, 0.62, jit=2.0)
           + melody_events(gv, BOSSA_B, 20, spb, 0.65, jit=2.0) + melody_events(gv, BOSSA_A, 28, spb, 0.6, jit=2.0)
           + melody_events(gv, BOSSA_OUT, 36, spb, 0.6, jit=2.0))
    for a, b, m, v in mel:
        st["vibes"].put(a, vibes_note(rng, m, b - a + 0.12, v, sr))
    n = st["vibes"].n
    vib_s = st["vibes"].buf * (1 + 0.16 * plfo(n, sr, 4.2))
    gtr_s = sfilt(st["gtr"].buf, sr, lambda f: m_hp(f, 70, 2) * m_peak(f, 200, 1.0, 1.5) * m_lp(f, 5500, 2), circular=True)
    mix = balance([
        (gtr_s, -23.0, -0.2), (st["bass"].buf, -24.5, 0.05), (st["brush"].buf, -32.0, 0.3),
        (st["rim"].buf, -31.5, -0.35), (st["kick"].buf, -31.0, 0.0), (st["hat"].buf, -38.0, 0.4),
        (vib_s, -22.0, 0.2), (pads.buf, -33.0, 0.0),
    ], sr)
    mix = G.music_reverb(rng, mix, sr, 2.3, 0.24)
    mix = tape(mix, sr, 7200.0, 30.0, 1.12)
    return wow_circ(mix, sr, 3.0, 0.3)


# =============================================================================
# MUSIC: br_axe  (carnival street band: brass riffs over a samba-reggae bateria,
#                 Bb major, 124 bpm, 40 bars of 4/4)
# =============================================================================

AXE_CH = ("Bb Bb Eb F7 "                                   # intro: bateria, then bass + guitar
          "Bb Bb Eb F7 Bb Gm Cm7|F7 Bb "                    # A: brass riff
          "Gm Gm Eb F Gm D7 Gm F7 "                         # B: alto sax over trombone pads
          "Eb F Dm7 Gm Cm7 F7 Bb F7 "                       # C: shout chorus
          "Eb F7 Eb F7 "                                    # break: surdos + brass stabs
          "Bb Bb Eb F7 Bb Gm Cm7|F7 Bb").split()            # A'
AXE_RIFF = seq("""
r:2 F4:1 G4:1 Bb4:2 D5:2 r:2 F5:2 Eb5:1 D5:1 C5:2 | D5:3 Bb4:1 r:2 F5:4 r:2 D5:2 C5:2 |
Bb4:2 r:1 G5:3 r:2 G5:2 F5:2 Eb5:2 C5:2 | D5:2 Eb5:2 F5:3 A4:1 r:2 C5:2 Eb5:2 r:2 |
D5:4 r:2 F4:1 G4:1 Bb4:2 D5:2 r:2 F5:2 | G5:3 F5:1 D5:2 Bb4:2 r:2 G4:2 Bb4:2 D5:2 |
Eb5:2 r:1 Eb5:3 D5:2 C5:4 A4:4 | Bb4:6 r:6 F4:2 A4:2
""")
AXE_RIFF_END = seq("F5:2 D5:2 Bb4:4 r:8")
AXE_SAX = seq("""
D5:6 C5:2 Bb4:2 A4:2 G4:4 | r:2 Bb4:2 D5:2 G5:4 F5:2 D5:4 | Eb5:4 D5:2 C5:2 Bb4:4 G4:4 |
A4:2 C5:2 F5:6 Eb5:2 D5:2 C5:2 | D5:6 Bb4:2 G4:2 Bb4:2 D5:4 | F#5:6 E5:2 D5:2 C5:2 A4:4 |
Bb4:4 A4:2 G4:2 D5:8 | r:4 C5:2 D5:2 Eb5:2 F5:2 G5:2 A5:2
""")
AXE_SHOUT = seq("""
Bb5:3 G5:3 Eb5:2 r:2 Bb5:2 G5:2 Bb5:2 | C6:3 A5:3 F5:2 r:2 C6:2 A5:2 C6:2 |
D6:4 C6:2 A5:2 F5:4 D5:4 | r:2 G5:2 Bb5:2 D6:2 r:2 C6:2 Bb5:2 G5:2 |
C6:3 Bb5:1 G5:2 Eb5:2 r:2 G5:2 Bb5:4 | A5:3 F5:1 Eb5:2 C5:2 r:2 Eb5:2 F5:4 |
D5:2 F5:2 Bb5:4 r:2 D6:2 C6:2 Bb5:2 | A5:6 G5:2 F5:2 Eb5:2 C5:4
""")
BB_MAJOR = [10, 0, 2, 3, 5, 7, 9]
SAMBA_REGGAE = (0, 3, 6, 10, 12)       # 3-3-4-2-4 accents of the samba-reggae caixa
AXE_BREAK = {28: ((0, 2), (3, 2), (6, 4)), 29: ((0, 2), (3, 2), (6, 2), (10, 2), (12, 4)),
             30: ((0, 2), (3, 2), (6, 4)), 31: ((0, 2), (4, 2), (8, 8))}   # bar -> stabs (step, length)


def harm_below(m: int, sym: str, scale_pcs: list = BB_MAJOR) -> int:
    """Second brass voice under lead note m: the closest chord tone a third or a fourth below,
    else a diatonic third below (a minor third under chromatic notes)."""
    pcs = chord_pcs(sym.split("/")[0])
    for d in (3, 4, 5):
        if (m - d) % 12 in pcs:
            return m - d
    if m % 12 not in scale_pcs:
        return m - 3
    cur, k = m, 0
    while k < 2:
        cur -= 1
        if cur % 12 in scale_pcs:
            k += 1
    return cur


def brass_events(gv: Groove, s: list, bar0: int, spb: int, chords: list, vel: float = 0.85,
                 legato: float = 0.8) -> list:
    """Brass lead line -> [(t_on, t_off, lead, harmony, vel, fall)]: detached articulation,
    off-beat accents, a fall-off ('caída') on long notes followed by a rest."""
    out = []
    for i, (st_, d, m) in enumerate(s):
        if m is None:
            continue
        nxt = s[i + 1] if i + 1 < len(s) else None
        rest_after = nxt is None or (nxt[2] is None and nxt[1] >= 2)
        bar, pos = divmod(st_, spb)
        sym = chord_at(chords, bar0 + bar, pos // 4)
        step = bar0 * spb + st_
        a = gv.t(step, 1.2)
        b = gv.t(step + d, 0) - (1 - legato) * gv.s16 * min(d, 2)
        acc = 1.0 + (0.1 if st_ % 2 else 0.0) + (0.06 if d <= 2 and st_ % 4 else 0.0)
        out.append((a, max(b, a + 0.06), m, harm_below(m, sym), gv.vel(vel * acc, 0.05),
                    3.0 if (d >= 4 and rest_after) else 0.0))
    return out


def sax_note(rng, midi_note: float, dur: float, vel: float, sr: int, fall: float = 0.0) -> np.ndarray:
    """Alto-sax-like note: the brass_note core with a wider scoop, more vibrato and a softer
    attack, plus breath noise following the note's envelope."""
    y = brass_note(rng, midi_note, dur, vel, sr, scoop=45.0, vib=18.0, fall=fall, att=0.04)
    k = max(3, ns(0.012, sr))
    env = np.convolve(np.abs(y), np.ones(k) / k, "same")
    br = sfilt(rng.standard_normal(len(y)), sr, lambda f: m_bp(f, 3200, 0.7))
    return y + 0.1 * env * br / (np.std(br) + 1e-9)


def trumpet(rng, m, d, v, sr, fall):
    return brass_note(rng, m, d, v, sr, 25.0, 8.0, fall, 0.022)


def trombone(rng, m, d, v, sr, fall):
    return brass_note(rng, m, d, v * 0.95, sr, 35.0, 6.0, fall, 0.04)


def alto(rng, m, d, v, sr, fall):
    return sax_note(rng, m, d, v, sr, fall)


def brass_section(rng, loop: Loop, events: list, sr: int, parts: list):
    """Renders harmonised brass events into a stereo Loop. parts: (instrument, 'lead'|'harm',
    transpose, gain, pan, players); every player gets its own detune, timing and level."""
    for a, b, lead, harm, v, fall in events:
        for inst, voice, tr, g, pn, players in parts:
            m = (lead if voice == "lead" else harm) + tr
            for p in range(players):
                y = inst(rng, m + rng.uniform(-0.07, 0.07), b - a, v * rng.uniform(0.92, 1.04), sr, fall)
                loop.put(a + rng.normal(0.0, 0.005), y, g / players, pn + (p - (players - 1) / 2) * 0.3)


def stab_voicing(sym: str) -> list[int]:
    """Brass-section chord stab: root low (trombones), close voicing above middle C, the bottom
    note of that voicing doubled an octave higher on top (lead trumpet)."""
    up = close_voicing(sym, 60)
    return [near(chord(sym)[0], 46)] + up + [up[0] + 12]


def mk_prato():
    """Pratos (hand cymbals of a carnival band): dense inharmonic modes plus a noisy wash."""
    def fn(rng, sr, vel):
        dur = 2.2
        fs = G.loguni(rng, 350, min(12000, 0.44 * sr), 60)
        modes = [(f, rng.uniform(0.25, 1.1) * (2000 / f) ** 0.3, rng.uniform(0.3, 1.0)) for f in fs]
        s = modal(sr, dur, modes, rng)
        wash = noise_hit(rng, sr, dur, 0.45, 2500, 12000, attack=0.002)
        return norm(mx(norm(s), 0.8 * norm(wash))) * vel
    return fn


def br_axe(rng):
    sr = SR_MUS
    bpm, spb, bars = 124.0, 16, 40
    gv = Groove(bpm, rng, micro=(0.0, 0.016, -0.004, 0.018), jitter_ms=4.0)
    L = bars * spb * gv.s16
    chords = bars_chords(AXE_CH, 4)
    assert len(chords) == bars
    kit = Kit(rng, sr)
    st = {k: Loop(L, sr, 1) for k in ("fundo", "dois", "dobra", "caixa", "repique", "timbal", "shaker", "prato",
                                       "bass", "gtr")}
    brass, sax, pads = Loop(L, sr, 2), Loop(L, sr, 2), Loop(L, sr, 2)

    def hit(stem, name, maker, step, vel, jit=1.0):
        st[stem].put(gv.t(step, jit), kit.hit(name, gv.vel(vel), maker))

    def section(bar: int) -> str:
        return ("intro" if bar < 4 else "A" if bar < 12 else "B" if bar < 20 else "C" if bar < 28
                else "break" if bar < 32 else "A2")

    calls = {3: 8, 19: 8, 27: 12, 39: 8}
    gb = PluckBank(rng, sr, 0.95, 0.993, variants=3)
    for bar in range(bars):
        sec = section(bar)
        s0 = bar * spb
        brk = sec == "break"
        # surdos: fundo (low) muted on 1/3, open on 2/4; segunda open on 1/3; dobra syncopates
        if bar == 31:
            for i, v in ((0, 0.6), (4, 0.7), (8, 0.85), (12, 1.0)):
                hit("fundo", "fo", mk_surdo(50.0, True, 1.1), s0 + i, v, 0.3)
                hit("dois", "do", mk_surdo(62.0), s0 + i, v * 0.9, 0.3)
                hit("dobra", "db", mk_surdo(78.0, True, 0.8), s0 + i, v * 0.8, 0.3)
        else:
            for i in (0, 8):
                hit("fundo", "fm", mk_surdo(50.0, False, 1.1), s0 + i, 0.45)
                hit("dois", "do", mk_surdo(62.0), s0 + i, 0.85)
            for i in (4, 12):
                hit("fundo", "fo", mk_surdo(50.0, True, 1.1), s0 + i, 1.0)
            if not brk:
                for i, v in ((3, 0.7), (6, 0.8), (11, 0.7), (14, 0.85)):
                    hit("dobra", "db", mk_surdo(78.0, True, 0.8), s0 + i, v)
        # caixa: samba-reggae accents with rim, ghost notes between; a roll builds the break
        if bar == 31:
            for i in range(spb):
                hit("caixa", "cx", mk_caixa(), s0 + i, 0.3 + 0.045 * i, 0.5)
        elif not brk:
            g = 0.8 if sec == "B" else 1.0
            for i in range(spb):
                if i in SAMBA_REGGAE:
                    hit("caixa", "cxr", mk_caixa(True), s0 + i, 0.92 * g)
                elif bar >= 2:
                    hit("caixa", "cx", mk_caixa(), s0 + i, (0.2 if i % 2 else 0.28) * g, 0.8)
        # timbau: slaps on 2 and 4, open tones between, a fill closing every eight bars
        if not brk and bar >= 2:
            pat = ((0, "bass", 0.6), (4, "slap", 0.9), (6, "open", 0.55), (7, "open", 0.45), (10, "open", 0.6),
                   (12, "slap", 0.95), (14, "open", 0.55))
            if bar % 8 == 7:
                pat = pat[:5] + ((12, "slap", 0.9), (13, "slap", 0.7), (14, "slap", 0.8), (15, "slap", 0.95))
            for i, k, v in pat:
                hit("timbal", "tb" + k, mk_timbal(k), s0 + i, v)
        if not brk or bar == 31:
            for i in range(spb):
                hit("shaker", "sh", mk_shaker(5600, 0.8, 0.02, 4500), s0 + i, (0.45, 0.25, 0.7, 0.3)[i % 4], 0.6)
        if bar in (4, 12, 20, 24, 28, 30, 32):
            hit("prato", "pr", mk_prato(), s0, 0.85, 0.3)
        if bar in calls:
            for i in range(calls[bar], spb):
                k = i - calls[bar]
                hit("repique", "rqr" if i in (12, 14, 15) else "rq", mk_repique(i in (12, 14, 15)), s0 + i,
                    0.5 + 0.06 * k, 0.5)
        # electric bass and guitar (enter in bar 2; only the stabs in the break)
        if bar < 2:
            continue
        if brk:
            for i, d in AXE_BREAK[bar]:
                r = near(chord(chord_at(chords, bar, i // 4))[0], 36)
                st["bass"].put(gv.t(s0 + i, 0.6), bass_pluck(rng, r, d * gv.s16 * 0.9, gv.vel(0.95), sr, 1.0, 0.12, 0.55, 0.04))
            continue
        nr = near(chord(chord_at(chords, bar + 1, 0))[0], 36)
        for i, kind, d, v in ((0, "R", 3, 0.95), (3, "R", 2, 0.6), (6, "5", 2, 0.7), (8, "R", 3, 0.85),
                              (11, "8", 1, 0.55), (12, "5", 2, 0.7), (14, "A", 2, 0.7)):
            r = near(chord(chord_at(chords, bar, i // 4))[0], 36)
            if kind == "R":
                m = r
            elif kind == "5":
                m = r + 7 if r + 7 <= 46 else r - 5
            elif kind == "8":
                m = r + 12
            else:
                m = nr - 1 if nr != r else (r + 7 if r + 7 <= 46 else r - 5)
            st["bass"].put(gv.t(s0 + i, 0.8), bass_pluck(rng, m, d * gv.s16 * 0.92, gv.vel(v), sr, 1.0, 0.12, 0.55, 0.04))
        for i, v in ((2, 0.6), (6, 0.72), (10, 0.6), (14, 0.75)):
            vo = close_voicing(chord_at(chords, bar, i // 4).split("/")[0], 60)
            s, _ = strum(gb, vo, 0.11, gv.vel(v), i in (6, 14), 0.004, rng)
            st["gtr"].put(gv.t(s0 + i, 1.0), s)

    # brass: riff (A, A'), alto sax (B) over trombone pads, shout chorus (C), stabs (break)
    parts = [(trumpet, "lead", 0, 1.0, 0.25, 2), (trumpet, "harm", 0, 0.75, -0.2, 2),
             (alto, "lead", -12, 0.5, -0.4, 1), (trombone, "harm", -12, 0.8, 0.05, 2)]
    riff2 = AXE_RIFF[:seq_index(AXE_RIFF, 7 * spb)] + [(7 * spb + a, d, m) for a, d, m in AXE_RIFF_END]
    for s, b0 in ((AXE_RIFF, 4), (AXE_SHOUT, 20), (riff2, 32)):
        brass_section(rng, brass, brass_events(gv, s, b0, spb, chords), sr, parts)
    for a, b, m, v in melody_events(gv, AXE_SAX, 12, spb, 0.78, accent_high=False, legato=0.95, jit=1.5):
        sax.put(a, sax_note(rng, m, b - a, v, sr, 0.0), 1.0, 0.1)
    for bar in range(12, 20):
        for m in close_voicing(chord_at(chords, bar, 0), 50):
            y = brass_note(rng, m + rng.uniform(-0.05, 0.05), spb * gv.s16 - 0.12, 0.42, sr, 10.0, 0.0, 0.0, 0.12)
            pads.put(gv.t(bar * spb, 0.5), y, 0.5, rng.uniform(-0.3, 0.3))
    for bar, stabs in AXE_BREAK.items():
        for j, (i, d) in enumerate(stabs):
            sym = chord_at(chords, bar, i // 4)
            hold = bar == 31 and j == len(stabs) - 1
            fall = 2.5 if (bar == 29 and j == len(stabs) - 1) else 0.0
            t0 = gv.t(bar * spb + i, 0.5)
            for k, m in enumerate(stab_voicing(sym)):
                y = brass_note(rng, m + rng.uniform(-0.06, 0.06), d * gv.s16 * (0.98 if hold else 0.8), 0.95, sr,
                               20.0, 0.0, fall, 0.02)
                if hold:
                    y = y * np.linspace(0.55, 1.1, len(y))
                brass.put(t0 + rng.normal(0, 0.004), y, 0.55, -0.4 + 0.8 * k / 5)

    brass_s = sfilt(brass.buf, sr, lambda f: m_hp(f, 90, 2) * m_peak(f, 2200, 1.0, 3.0) * m_lp(f, 9000, 2), circular=True)
    sax_s = sfilt(sax.buf, sr, lambda f: m_peak(f, 750, 1.0, 4) * m_peak(f, 2500, 1.2, 2.5) * m_hp(f, 160, 2)
                  * m_lp(f, 7500, 2), circular=True)
    g = st["gtr"].buf
    gtr_s = sfilt(np.tanh(2.2 * g / (peak(g) + 1e-9)), sr,
                  lambda f: m_hp(f, 180, 2) * m_peak(f, 1600, 1.0, 4) * m_lp(f, 4200, 2), circular=True)
    mix = balance([
        (st["fundo"].buf, -26.5, 0.0), (st["dois"].buf, -29.0, -0.2), (st["dobra"].buf, -30.0, 0.25),
        (st["caixa"].buf, -29.0, -0.3), (st["repique"].buf, -29.0, 0.4), (st["timbal"].buf, -29.5, 0.35),
        (st["shaker"].buf, -33.0, -0.45), (st["prato"].buf, -33.0, 0.3),
        (st["bass"].buf, -26.5, 0.0), (gtr_s, -30.0, -0.35),
        (brass_s, -20.5, 0.0), (sax_s, -21.5, 0.0), (pads.buf, -27.0, 0.0),
    ], sr)
    mix = G.music_reverb(rng, mix, sr, 2.0, 0.22)
    mix = tape(mix, sr, 9000.0, 30.0, 1.25)
    return wow_circ(mix, sr, 1.2, 0.35)


# =============================================================================
# MUSIC: br_tensao  (chase tension: berimbau, surdo heartbeat, drones; A Phrygian,
#                    98 bpm, 32 bars of 4/4)
# =============================================================================

TENSAO_PADS = ((0, (45, 46, 52)), (8, (41, 48, 52, 58)), (16, (50, 57, 58, 63)), (24, (45, 52, 53, 58)))
TENSAO_ROOT = {0: 33, 8: 29, 16: 38, 24: 33}     # bass pulse root per eight-bar block (A1, F1, D2, A1)
BERIMBAU_P1 = ((0, "tch", 0.5), (2, "tch", 0.55), (4, "dom", 0.95), (8, "dim", 0.85))
BERIMBAU_P2 = ((0, "tch", 0.5), (2, "tch", 0.55), (4, "dom", 0.95), (6, "dim", 0.7), (8, "dim", 0.85),
               (12, "wah", 0.9), (14, "tch", 0.5))


def br_tensao(rng):
    sr = SR_MUS
    bpm, spb, bars = 98.0, 16, 32
    gv = Groove(bpm, rng, micro=(0.0, 0.01, 0.0, 0.012), jitter_ms=5.0)
    L = bars * spb * gv.s16
    kit = Kit(rng, sr)
    st = {k: Loop(L, sr, 1) for k in ("surdo", "berimbau", "atabaque", "ganza", "cuica", "agogo", "pulse")}
    pads = Loop(L, sr, 2)

    def hit(stem, name, maker, step, vel, jit=1.0):
        st[stem].put(gv.t(step, jit), kit.hit(name, gv.vel(vel), maker))

    def bstroke(kind: str, wah: float = 0.0):
        return lambda rng_, sr_, vel: berimbau_stroke(rng_, sr_, kind, 110.0, vel, wah=wah)
    strokes = {"tch": ("bch", bstroke("chiado")), "dom": ("bdom", bstroke("dom")), "dim": ("bdim", bstroke("dim")),
               "wah": ("bwah", bstroke("dom", 1.0))}
    for bar in range(bars):
        s0 = bar * spb
        # surdo heartbeat (lub-dub), a muted third beat joins from bar 16
        for i, v in ((0, 1.0), (2, 0.62), (8, 0.95), (10, 0.6)):
            lub = v > 0.8
            hit("surdo", "lub" if lub else "dub", mk_surdo(46.0, True, 1.25) if lub else mk_surdo(52.0, True, 0.8),
                s0 + i, v, 0.5)
        if bar >= 16:
            for i in (4, 12):
                hit("surdo", "smute", mk_surdo(46.0, False, 1.25), s0 + i, 0.35, 0.5)
        # berimbau: Angola-like toque, a busier variation every other four bars
        for i, kind, v in (BERIMBAU_P1 if (bar // 4) % 2 == 0 else BERIMBAU_P2):
            name, mk = strokes[kind]
            hit("berimbau", name, mk, s0 + i, v, 0.8)
        if bar >= 8:
            pat = [(0, "bass", 0.8), (3, "mute", 0.4), (4, "open", 0.7), (6, "slap", 0.8), (8, "bass", 0.7),
                   (10, "open", 0.6), (11, "open", 0.55), (12, "slap", 0.85), (14, "mute", 0.45)]
            if bar % 4 == 3:
                pat[-1:] = [(14, "slap", 0.7), (15, "slap", 0.85)]
            for i, k, v in pat:
                hit("atabaque", "at" + k, mk_conga(k), s0 + i, v)
        if bar >= 16:
            for i in range(spb):
                hit("ganza", "gz", mk_shaker(5000, 0.8, 0.022, 3500), s0 + i, (0.35, 0.2, 0.5, 0.25)[i % 4], 0.6)
        if bar % 4 == 0 and bar >= 4:
            f0 = (430.0, 520.0, 390.0)[(bar // 4) % 3]
            st["cuica"].put(gv.t(s0 + 8, 0.5), cuica(rng, sr, [(0, f0), (0.3, f0 * 1.3), (1, f0 * 0.72)], 1.5, 0.8))
        if bar % 8 == 6:
            hit("agogo", "agL", mk_agogo(329.6), s0, 0.8, 0.3)
            hit("agogo", "agH", mk_agogo(466.2), s0 + 6, 0.7, 0.3)
        if bar >= 8:
            r = TENSAO_ROOT[bar // 8 * 8]
            for i, v in ((0, 0.9), (3, 0.6), (6, 0.7), (10, 0.65), (12, 0.75)):
                st["pulse"].put(gv.t(s0 + i, 0.5), bass_pluck(rng, r, 1.6 * gv.s16, gv.vel(v), sr, 0.5, 0.18, 0.12, 0.05))
    for bar0, notes in TENSAO_PADS:
        for m in notes:
            pads.put(gv.t(bar0 * spb, 0), G.pad_note(rng, m2f(m), 8 * spb * gv.s16 - 2.0, sr, att=4.0, rel=3.0,
                                                      bright=0.35, voices=3, det=9.0), 0.5)
    n = pads.n
    drone = G.drone_loop(rng, n, sr, [55.0, m2f(40), 110.0], nh=24, bright_hz=0.05, amp_hz=0.08, det=7.0)
    ago = G.music_reverb(rng, st["agogo"].buf, sr, 4.0, 0.7)
    mix = balance([
        (drone, -27.0, 0.0), (st["surdo"].buf, -24.0, 0.0), (st["berimbau"].buf, -22.0, -0.25),
        (st["atabaque"].buf, -28.0, 0.3), (st["ganza"].buf, -34.0, 0.45), (st["cuica"].buf, -29.0, -0.5),
        (ago, -32.0, 0.0), (pads.buf, -29.0, 0.0), (st["pulse"].buf, -28.0, 0.0),
    ], sr)
    mix = G.music_reverb(rng, mix, sr, 2.8, 0.3)
    mix = tape(mix, sr, 7000.0, 28.0, 1.2)
    return wow_circ(mix, sr, 2.0, 0.3)


# =============================================================================
# SFX (mono 22050 Hz). One-shots are finished by gen_audio.finish_oneshot (peak -1 dBFS).
# =============================================================================

def street_echo(rng, sr: int, rt: float = 2.6) -> np.ndarray:
    """Impulse response of a loud bang over a street: diffuse tail plus slap-back clusters
    from facades further and further away (gen_audio.urban_tail_ir)."""
    return G.urban_tail_ir(rng, sr, rt, [(0.17, 0.5), (0.39, 0.38), (0.66, 0.26), (1.02, 0.16), (1.5, 0.09)])


def rojao(v: int):
    """Rojão (skyrocket): ignition fizz and lift-off, a whistle rising while it climbs, then a
    sharp bang high over the street with echoes from the buildings (v1: double crack)."""
    def fn(rng):
        sr = SR
        wdur = (1.7, 1.15)[v]
        n = ns(0.12 + wdur + 4.2, sr)
        out = np.zeros(n)
        m = ns(0.5, sr)
        fizz = crackle(rng, m, sr, 1800, env_ad(m, sr, 0.004, 0.16), 1.3)
        add(out, 0, 0.3 * norm(sfilt(fizz, sr, lambda f: m_hp(f, 1500, 2))))
        lift = G.whoosh(rng, sr, 0.45, [(0, 500), (1, 2200)], [(0, 0), (0.2, 1), (1, 0)], 0.8)
        add(out, ns(0.03, sr), 0.45 * norm(lift))
        mw = ns(wdur, sr)
        t = tv(mw, sr)
        f_lo, f_hi = ((1150.0, 2900.0), (1450.0, 3250.0))[v]
        f = f_lo + (f_hi - f_lo) * (1 - (1 - t / wdur) ** 1.6)
        f = f * (1 + 0.01 * lfo_noise(rng, mw, sr, 45, False))
        ph = TAU * np.cumsum(f) / sr
        tone = np.sin(ph) + 0.22 * np.sin(2 * ph + 0.4) + 0.07 * np.sin(3 * ph + 1.0)
        hiss = stft_filter(rng.standard_normal(mw), sr, lambda fr, tm: m_glog(fr, np.interp(tm, t, f), 0.1),
                           nfft=512, hop=128)
        amp = env_pts(mw, sr, [(0, 0), (0.06, 0.8), (0.5 * wdur, 1.0), (0.97 * wdur, 0.75), (wdur, 0)])
        amp *= np.clip(1 + 0.3 * lfo_noise(rng, mw, sr, 30, False), 0.3, None) * np.linspace(1.0, 0.55, mw)
        add(out, ns(0.1, sr), 0.32 * (0.75 * norm(tone) + 0.6 * norm(hiss)) * amp)
        tb = ns(0.1 + wdur + 0.04, sr)
        p = dict(boom=(105, 36, 0.11), tau=0.018, tau2=0.09, lpf=5500, crack=0.0005, mech=[], ring=None, low=1.4)
        dry = G.gun_dry(rng, sr, p, 1.4)
        if v == 1:
            add(dry, ns(0.075, sr), 0.65 * G.gun_dry(rng, sr, dict(p, boom=(130, 44, 0.07)), 1.3))
        dry = norm(dry)
        add(out, tb, dry)
        add(out, tb, 0.6 * norm(fftconv(dry, street_echo(rng, sr, 2.6))))
        return out, dict(limit=2.0)
    return fn


def pea_whistle(rng, sr: int, dur: float, f0: float, swell: float = 0.0) -> np.ndarray:
    """Pea whistle blast: a ~3 kHz tone warbled by the spinning pea (AM/FM near 30 Hz), breath
    noise around the pitch, a breathy tongue attack and a quick stop."""
    rel = 0.04
    n = ns(dur + rel, sr)
    t = tv(n, sr)
    rate = rng.uniform(26.0, 34.0) * (1 + 0.12 * lfo_noise(rng, n, sr, 5.0, False))
    w = np.sin(TAU * np.cumsum(rate) / sr)
    f = f0 * (1 + 0.03 * w + 0.004 * lfo_noise(rng, n, sr, 3.0, False)) * (1 - 0.05 * np.exp(-t / 0.02))
    ph = TAU * np.cumsum(f) / sr
    tone = np.sin(ph) + 0.1 * np.sin(2 * ph + 0.5)
    am = (1 + 0.6 * w * np.clip(1 + 0.2 * lfo_noise(rng, n, sr, 8.0, False), 0, None)) / 1.6
    nz = sfilt(rng.standard_normal(n), sr, lambda fr: m_bp(fr, f0, 6.0))
    env = env_pts(n, sr, [(0, 0), (0.012, 1.0), (dur, 1.0 + swell), (dur + rel, 0)])
    y = (norm(tone) * am + 0.22 * norm(nz) * (0.6 + 0.4 * np.abs(w))) * env
    k = ns(0.03, sr)
    chiff = sfilt(rng.standard_normal(k), sr, lambda fr: m_hp(fr, 2500, 2)) * np.exp(-tv(k, sr) / 0.008)
    y[:k] += 0.25 * norm(chiff)
    return y


def apito(v: int):
    """Referee-style pea whistle: v0 one long blast, v1 two short blasts and a long one."""
    def fn(rng):
        sr = SR
        f0 = rng.uniform(3000, 3300)
        blasts = (((0.0, 1.15, 0.12),), ((0.0, 0.13, 0.0), (0.26, 0.13, 0.0), (0.52, 0.8, 0.1)))[v]
        out = np.zeros(ns(blasts[-1][0] + blasts[-1][1] + 1.2, sr))
        for t0, d, sw in blasts:
            add(out, ns(t0, sr), pea_whistle(rng, sr, d, f0 * rng.uniform(0.995, 1.005), sw))
        ir = make_ir(sr, 1.0, rng, pre=0.01, damp=0.6, er=4)
        return reverb(out, ir, 0.15)
    return fn


def pandeiro_groove(v: int):
    """Pandeiro alone: v0 samba (thumb-fingertips-heel with the open bass on 2), v1 partido
    alto with slaps, ending with a jingle roll (rufo) and a slap."""
    def fn(rng):
        sr = SR
        if v == 0:
            gv = Groove(100.0, rng, micro=(0.0, 0.012, -0.018, -0.045), jitter_ms=4.0)
            pat = [("thumb", .7), ("tip", .4), ("heel", .5), ("tip", .8), ("open", .75), ("tip", .42), ("heel", .5), ("tip", .9)] * 2
            pat += [("open", 0.95)]
        else:
            gv = Groove(94.0, rng, micro=(0.0, 0.02, -0.01, -0.03), jitter_ms=4.0)
            pat = [("thumb", .7), ("tip", .4), ("slap", .75), ("tip", .45), ("open", .7), ("tip", .4), ("slap", .8), ("tip", .5),
                   ("thumb", .65), ("tip", .4), ("heel", .5), ("slap", .85), ("open", .75), ("tip", .45), ("slap", .8), ("tip", .55)]
        out = np.zeros(ns(len(pat) * gv.s16 + 2.0, sr))
        t0 = 0.03
        for i, (k, vel) in enumerate(pat):
            add(out, ns(t0 + gv.t(i), sr), mk_pandeiro(k)(rng, sr, gv.vel(vel)))
        if v == 1:
            tr = t0 + gv.t(len(pat), 0)
            for j in range(14):
                add(out, ns(tr + j * 0.024 + rng.uniform(0, 0.004), sr), (0.25 + 0.04 * j) * jingles(rng, sr, 0.12))
            add(out, ns(tr + 14 * 0.024 + 0.02, sr), mk_pandeiro("slap")(rng, sr, 1.0))
        ir = make_ir(sr, 0.6, rng, pre=0.005, damp=0.6, er=5)
        return reverb(out, ir, 0.12)
    return fn


TRIO_CH = "Bb Gm Eb F7".split()
TRIO_HOOK = seq("D5:2 r:1 D5:1 F5:2 D5:2 r:2 Bb4:2 C5:2 D5:2 | Bb4:3 G4:3 r:2 G4:2 Bb4:2 D5:4 | "
                "Eb5:2 r:1 Eb5:1 G5:2 Eb5:2 r:2 C5:2 D5:2 Eb5:2 | F5:3 Eb5:3 D5:2 C5:4 A4:2 C5:2")


def trio_som(rng):
    """Trio elétrico heard from the street: a four-bar axé loop (bateria, bass, guitar, brass
    hook) through overdriven PA horns and subs (boomy, honky, clipped), with slap echoes off the
    facades and air absorption. Everything is circular: the loop is seamless."""
    sr = SR
    bpm, spb, bars = 120.0, 16, 4
    gv = Groove(bpm, rng, micro=(0.0, 0.016, -0.004, 0.018), jitter_ms=3.0)
    L = bars * spb * gv.s16
    chords = bars_chords(TRIO_CH, 4)
    kit = Kit(rng, sr, variants=4)
    st = {k: Loop(L, sr, 1) for k in ("surdo", "caixa", "timbal", "shaker", "bass", "gtr", "brass")}

    def hit(stem, name, maker, step, vel, jit=1.0):
        st[stem].put(gv.t(step, jit), kit.hit(name, gv.vel(vel), maker))

    gb = PluckBank(rng, sr, 0.95, 0.993, variants=2)
    for bar in range(bars):
        s0 = bar * spb
        for i in (0, 8):
            hit("surdo", "fm", mk_surdo(50.0, False, 1.1), s0 + i, 0.45)
            hit("surdo", "do", mk_surdo(62.0), s0 + i, 0.8)
        for i in (4, 12):
            hit("surdo", "fo", mk_surdo(50.0, True, 1.1), s0 + i, 1.0)
        for i, v in ((3, 0.6), (6, 0.7), (11, 0.6), (14, 0.75)):
            hit("surdo", "db", mk_surdo(78.0, True, 0.8), s0 + i, v)
        for i in range(spb):
            if i in SAMBA_REGGAE:
                hit("caixa", "cxr", mk_caixa(True), s0 + i, 0.92)
            else:
                hit("caixa", "cx", mk_caixa(), s0 + i, 0.24, 0.8)
            hit("shaker", "sh", mk_shaker(5600, 0.8, 0.02, 4500), s0 + i, (0.45, 0.25, 0.7, 0.3)[i % 4], 0.6)
        for i, k, v in ((0, "bass", 0.6), (4, "slap", 0.9), (6, "open", 0.55), (10, "open", 0.6), (12, "slap", 0.95),
                        (14, "open", 0.55)):
            hit("timbal", "tb" + k, mk_timbal(k), s0 + i, v)
        r = near(chord(chord_at(chords, bar, 0))[0], 36)
        nr = near(chord(chord_at(chords, bar + 1, 0))[0], 36)
        for i, m, d, v in ((0, r, 3, 0.95), (3, r, 2, 0.6), (6, r + 7 if r + 7 <= 46 else r - 5, 2, 0.7), (8, r, 3, 0.85),
                           (11, r + 12, 1, 0.55), (12, r + 7 if r + 7 <= 46 else r - 5, 2, 0.7), (14, nr - 1, 2, 0.7)):
            st["bass"].put(gv.t(s0 + i, 0.8), bass_pluck(rng, m, d * gv.s16 * 0.92, gv.vel(v), sr, 1.0, 0.12, 0.55, 0.04))
        for i, v in ((2, 0.6), (6, 0.72), (10, 0.6), (14, 0.75)):
            s, _ = strum(gb, close_voicing(chord_at(chords, bar, i // 4), 60), 0.11, gv.vel(v), i in (6, 14), 0.004, rng)
            st["gtr"].put(gv.t(s0 + i, 1.0), s)
    parts = [(trumpet, "lead", 0, 1.0, 0.0, 2), (trumpet, "harm", 0, 0.7, 0.0, 1), (alto, "lead", -12, 0.45, 0.0, 1),
             (trombone, "harm", -12, 0.8, 0.0, 1)]
    brass_section(rng, st["brass"], brass_events(gv, TRIO_HOOK, 0, spb, chords, 0.9), sr, parts)
    mix = balance([
        (st["surdo"].buf, -24.0, 0.0), (st["caixa"].buf, -28.0, 0.0), (st["timbal"].buf, -29.0, 0.0),
        (st["shaker"].buf, -33.0, 0.0), (st["bass"].buf, -24.5, 0.0), (st["gtr"].buf, -29.0, 0.0),
        (st["brass"].buf, -21.0, 0.0),
    ], sr).mean(axis=0)
    x = sfilt(mix, sr, lambda f: m_hp(f, 45, 3) * m_peak(f, 90, 1.2, 7) * m_peak(f, 2000, 1.0, 5) * m_lp(f, 5500, 3),
              circular=True)
    x = np.clip(1.15 * np.tanh(2.6 * x / peak(x)), -0.92, 0.92)          # PA amps pushed into clipping
    y = x.copy()
    for d, g in ((0.071, 0.38), (0.123, 0.27), (0.184, 0.2), (0.29, 0.12)):  # facades across the street
        y += g * np.roll(x, ns(d, sr))
    y = reverb(y, make_ir(sr, 1.8, rng, pre=0.02, damp=0.8, er=0, attack=0.03), 0.35, 1.0, circular=True)
    return sfilt(y, sr, lambda f: m_lp(f, 4200, 2) * m_hp(f, 40, 2), circular=True)


def radio_band(x: np.ndarray, sr: int, lo: float = 280.0, hi: float = 4800.0, drive: float = 1.6) -> np.ndarray:
    """Small radio loudspeaker: band-limited, a presence bump, a little saturation."""
    y = sfilt(x, sr, lambda f: m_hp(f, lo, 2) * m_lp(f, hi, 3) * m_peak(f, 1500, 1.0, 3))
    return sat(norm(y), drive)


def radio_estatica(v: int):
    """Radio static: v0 FM hiss burst with squelch flutter, v1 AM tuning sweep (heterodyne
    whistles, garbled distant music, crackle), v2 crackling atmospherics fading out."""
    def fn(rng):
        sr = SR
        dur = (1.4, 2.2, 2.8)[v]
        n = ns(dur, sr)
        t = tv(n, sr)
        if v == 0:
            env = env_pts(n, sr, [(0, 0), (0.02, 1), (dur - 0.3, 0.9), (dur - 0.06, 0.35), (dur, 0)])
            flutter = np.clip(1 + 0.5 * lfo_noise(rng, n, sr, 18, False), 0.15, None)
            chop = np.ones(n)
            for c in rng.uniform(0.25, dur - 0.3, 3):
                chop *= 1 - 0.85 * np.exp(-0.5 * ((t - c) / 0.012) ** 2)
            y = sfilt(rng.standard_normal(n), sr, lambda f: m_hp(f, 150, 2) * m_lp(f, 7000, 2)) * env * flutter * chop
            y += 0.6 * crackle(rng, n, sr, 40, env, 1.5)
            return radio_band(y, sr, 200.0, 6500.0, 1.4)
        if v == 1:
            floor = 0.4 * sfilt(rng.standard_normal(n), sr, lambda f: m_bp(f, 1200, 0.5))
            tones = np.zeros(n)
            for tc, slope, a in ((0.35, 5200.0, 1.0), (1.15, -4200.0, 0.8), (1.8, 6500.0, 0.6)):
                f = 30.0 + np.abs(slope * (t - tc))
                g = a * np.exp(-((t - tc) / 0.45) ** 2) * np.clip(1 - f / 6000.0, 0, 1)
                tones += g * np.sin(TAU * np.cumsum(f) / sr)
            garble = np.zeros(n)
            for t0 in (0.55, 1.4):
                m = ns(0.32, sr)
                tm = tv(m, sr)
                c = sum(np.sin(TAU * m2f(mm) * tm * (1 + 0.01 * np.sin(TAU * 7 * tm))) for mm in (62, 66, 69))
                c *= np.clip(lfo_noise(rng, m, sr, 25, False), 0, None) * np.sin(np.pi * tm / 0.32)
                add(garble, ns(t0, sr), lp(c, 1400, sr))
            y = floor + 0.5 * norm(tones) + 0.35 * norm(garble) + 0.5 * crackle(rng, n, sr, 60, None, 1.5)
            return radio_band(fades(y, sr, 0.02, 0.15), sr)
        env = env_pts(n, sr, [(0, 0), (0.015, 1), (0.6 * dur, 0.6), (dur, 0)])
        bursts = np.zeros(n)
        for t0 in rng.uniform(0.0, dur - 0.4, 6):
            m = ns(rng.uniform(0.05, 0.18), sr)
            add(bursts, ns(t0, sr), rng.uniform(0.4, 1.0) * rng.standard_normal(m) * np.sin(np.pi * np.arange(m) / m) ** 2)
        hiss = 0.35 * sfilt(rng.standard_normal(n), sr, lambda f: m_hp(f, 300, 2) * m_lp(f, 6000, 2))
        y = (hiss * np.clip(1 + 0.6 * lfo_noise(rng, n, sr, 9, False), 0.1, None) + 1.2 * crackle(rng, n, sr, 220, None, 2.5)
             + 0.6 * bursts) * env
        return radio_band(y, sr, 250.0, 5500.0, 1.5)
    return fn


def chime(f: float, dur: float, sr: int, vel: float = 1.0) -> np.ndarray:
    """Tuned chime (additive, alias-free): partials 1, 2.0, 2.76, 4.07, 5.4 with faster decay
    for the upper ones, soft mallet attack."""
    n = ns(dur, sr)
    t = tv(n, sr)
    y = np.zeros(n)
    for r, a, d in ((1.0, 1.0, 1.0), (2.0, 0.45, 0.6), (2.76, 0.35, 0.45), (4.07, 0.18, 0.3), (5.4, 0.1, 0.2)):
        if f * r < 0.45 * sr:
            y += a * np.sin(TAU * f * r * t) * np.exp(-t / (0.5 * dur * d))
    y *= 1 - np.exp(-t / 0.0015)
    return fades(norm(y) * vel, sr, 0, 0.1)


def synth_note(rng, f: float, dur: float, vel: float, sr: int, cutoff: float = 2500.0, env_amt: float = 3.0,
               att: float = 0.004, decay: float = 0.4, sustain: float = 0.5, rel: float = 0.25) -> np.ndarray:
    """Two detuned sawtooth oscillators through a low-pass whose cutoff follows an envelope
    (applied per harmonic, so nothing aliases)."""
    n = ns(dur + rel, sr)
    t = tv(n, sr)
    eg = sustain + (1 - sustain) * np.exp(-t / decay)
    s = ns(dur, sr)
    eg[s:] *= np.exp(-(t[s:] - t[s]) / (rel / 3))
    fc = cutoff * (1 + env_amt * np.exp(-t / (0.6 * decay)))
    y = np.zeros(n)
    for det in (-6.0, 6.0):
        fo = f * 2 ** (det / 1200)
        ph0 = rng.uniform(0, TAU)
        for k in range(1, int(0.44 * sr / fo) + 1):
            y += (1 / k) / np.sqrt(1 + (k * fo / fc) ** 4) * np.sin(k * (TAU * fo * t + ph0))
    a = 1 - np.exp(-t / att)
    return fades(y * eg * a * vel / 2, sr, 0, 0.03)


def radio_vinheta(v: int):
    """Station jingle (no voice): v0 four chimes over a maj9 synth swell and a synth stab, v1 a
    synth arpeggio into a held maj9 chord with chimes. Band-limited like an FM receiver."""
    def fn(rng):
        sr = SR
        out = np.zeros(ns(4.2, sr))
        if v == 0:
            sweep = G.whoosh(rng, sr, 0.3, [(0, 800), (1, 5000)], [(0, 0), (0.7, 1), (1, 0)], 0.7)
            add(out, 0, 0.25 * norm(sweep))
            for i, nt in enumerate(("E5", "G5", "C6", "B5")):
                add(out, ns(0.25 + 0.12 * i, sr), 0.55 * chime(G.hz(nt), 1.8, sr, 1.0 - 0.08 * i))
            for nt in ("C3", "G3", "E4", "B4", "D5"):
                p = G.pad_note(rng, G.hz(nt), 1.9, sr, att=0.3, rel=0.9, bright=0.5, voices=2, det=8).mean(axis=0)
                add(out, ns(0.25, sr), 0.18 * p)
            for nt in ("E4", "G4", "B4", "D5"):
                add(out, ns(0.73, sr), 0.2 * synth_note(rng, G.hz(nt), 0.18, 1.0, sr, 1800.0, 4.0, decay=0.12, sustain=0.2))
            add(out, ns(0.25, sr), 0.5 * synth_note(rng, G.hz("C2"), 1.6, 1.0, sr, 400.0, 1.0, decay=0.5, sustain=0.6))
            for j in range(7):
                add(out, ns(0.85 + 0.15 * j + rng.uniform(0, 0.05), sr),
                    0.12 * chime(m2f(84 + int(rng.choice([0, 2, 4, 7, 9, 12]))), 0.6, sr, 1.0 - 0.1 * j))
        else:
            for i, nt in enumerate(("D4", "F#4", "A4", "C#5", "E5", "F#5", "A5", "C#6")):
                add(out, ns(0.1 * i, sr), 0.28 * synth_note(rng, G.hz(nt), 0.09, 0.8 + 0.03 * i, sr, 2200.0, 3.0,
                                                            decay=0.08, sustain=0.15, rel=0.15))
            for nt in ("D3", "A3", "F#4", "C#5", "E5"):
                p = G.pad_note(rng, G.hz(nt), 1.6, sr, att=0.08, rel=1.1, bright=0.55, voices=2, det=9).mean(axis=0)
                add(out, ns(0.8, sr), 0.2 * p)
            add(out, ns(0.8, sr), 0.5 * synth_note(rng, G.hz("D2"), 1.4, 1.0, sr, 450.0, 1.5, decay=0.4, sustain=0.6))
            add(out, ns(0.8, sr), 0.5 * chime(G.hz("A5"), 2.2, sr))
            add(out, ns(0.95, sr), 0.45 * chime(G.hz("F#5"), 2.0, sr))
            add(out, ns(1.1, sr), 0.4 * chime(G.hz("D6"), 2.0, sr))
        y = radio_band(out, sr, 120.0, 7000.0, 1.3)
        return y + 0.004 * sfilt(rng.standard_normal(len(y)), sr, lambda f: m_hp(f, 2000, 2)) * (np.abs(y) > 1e-4)
    return fn


MOTO_MODES = [(118, 0.022, 1.0), (236, 0.014, 0.75), (470, 0.009, 0.5), (930, 0.006, 0.32), (1750, 0.0035, 0.2),
              (2900, 0.002, 0.1)]


def moto_kernels(rng, sr: int, count: int = 6) -> list:
    """Exhaust pops of a small single: a sharp pressure pulse through the header/muffler modes."""
    out = []
    for _ in range(count):
        m = ns(0.07, sr)
        exc = lp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.0025), 2200, sr)
        ir = modal(sr, 0.07, [(f * rng.uniform(.96, 1.04), d, a) for f, d, a in MOTO_MODES], rng)
        out.append(norm(fftconv(exc, ir)[:m]))
    return out


def moto_firings(rng, sr: int, n: int, times: np.ndarray, gains: np.ndarray, wrap: bool) -> np.ndarray:
    """Engine firing train for a single-cylinder engine (random kernel per firing)."""
    kers = moto_kernels(rng, sr)
    pos = (np.asarray(times) * sr).astype(np.int64)
    return scatter(n, kers, pos, np.asarray(gains), rng.integers(0, len(kers), len(pos)), wrap=wrap)


def moto_engine_loop(rng):
    """Small single-cylinder four-stroke (a 125-150 cc street bike) holding ~3200 rpm: 26.75
    exhaust pops a second with cycle-to-cycle roughness and the odd weak firing, valve-train
    ticks, piston slap, intake honk and a faint cam-chain whine. 8 s, every rate is a whole
    number of cycles: seamless."""
    sr = SR
    L = 8.0
    n = ns(L, sr)
    nf = 214
    ff = nf / L
    times = np.mod(np.arange(nf) / ff + rng.normal(0, 0.0005, nf), L)
    gains = (1 + 0.13 * rng.standard_normal(nf)) * np.where(rng.random(nf) < 0.03, 0.55, 1.0)
    eng = moto_firings(rng, sr, n, times, gains, True)
    tick = [metal_click(rng, sr, (2700, 4400, 6600), 0.003, 0.02, 0.0002, 0.2) for _ in range(3)]
    tpos = ((np.arange(nf) + 0.37) / ff * sr).astype(np.int64)
    ticks = scatter(n, tick, tpos, 0.6 + 0.25 * rng.random(nf), rng.integers(0, 3, nf), wrap=True)
    m = ns(0.02, sr)
    thud = [norm(modal(sr, 0.02, [(620, 0.004, 1.0), (1100, 0.003, 0.5)], rng))]
    spos = ((np.arange(2 * nf) + 0.2) / (2 * ff) * sr).astype(np.int64)
    slap = scatter(n, thud, spos, 0.5 + 0.2 * rng.random(2 * nf), np.zeros(2 * nf, int), wrap=True)
    tt = tv(n, sr)
    intake = sfilt(colored(rng, n, sr, -2.0), sr, lambda f: m_bp(f, 480, 1.2), circular=True)
    intake *= (0.5 + 0.5 * np.cos(TAU * ff * tt + 1.0)) ** 2
    whine = np.sin(TAU * (round(749.0 * L) / L) * tt)
    out = nrms(eng) + 0.07 * nrms(ticks) + 0.05 * nrms(slap) + 0.14 * nrms(intake) + 0.006 * whine
    out = sfilt(out, sr, lambda f: m_lp(f, 4500, 2) * m_hp(f, 30, 2), circular=True)
    return sat(norm(out), 1.8, 0.08)


def moto_start(v: int):
    """Starting the bike: v0 kick start (lever clunk, two slow compression strokes, catch),
    v1 electric start (starter motor whine, catch). Both blip the throttle and settle to idle,
    then fade so the running loop can take over."""
    def fn(rng):
        sr = SR
        dur = 3.4
        n = ns(dur, sr)
        out = np.zeros(n)
        if v == 0:
            add(out, 0, 0.5 * metal_click(rng, sr, (900, 1700, 2600), 0.02, 0.12, 0.0006, 0.4))
            add(out, 0, 0.6 * G.thump(rng, sr, 120, 60, 0.05, 0.3))
            for tc in (0.12, 0.33):
                m = ns(0.16, sr)
                ch = lp(rng.standard_normal(m), 400, sr) * np.sin(np.pi * np.arange(m) / m) ** 2
                add(out, ns(tc, sr), 0.45 * norm(ch))
            add(out, ns(0.42, sr), 0.4 * metal_click(rng, sr, (1300, 2400, 3500), 0.012, 0.06, 0.0004, 0.3))
            t_catch = 0.5
        else:
            add(out, 0, 0.35 * metal_click(rng, sr, (1700, 2900, 4200), 0.008, 0.04, 0.0002, 0.3))
            cr = G.crank(rng, sr, 0.75, [(0, 6.5), (1, 7.5)], [(0, 300), (0.25, 380), (1, 400)])
            add(out, ns(0.03, sr), 0.55 * cr * G.contour(len(cr), sr, 0.75, [(0, 0), (0.05, 1), (0.85, 1), (1, 0.2)]))
            t_catch = 0.7
        tr = np.arange(ns(dur - t_catch, sr)) / sr
        rate = np.interp(tr, [0, 0.12, 0.35, 0.6, 1.0, 1.6, 2.7], [7, 15, 42, 48, 30, 21, 20])
        ph = np.cumsum(rate / sr)
        idx = np.nonzero(np.diff(np.floor(ph)) > 0)[0] + 1
        g = np.interp(idx / sr, [0, 0.35, 0.6, 1.2, 2.7], [0.8, 1.0, 1.0, 0.7, 0.6]) * (1 + 0.12 * rng.standard_normal(len(idx)))
        eng = moto_firings(rng, sr, n, idx / sr + t_catch, g, False)
        add(out, 0, 0.9 * norm(eng))
        out = sat(norm(out), 1.8, 0.06)
        out *= G.contour(n, sr, dur, [(0, 1), (0.82, 1), (1, 0)])
        ir = make_ir(sr, 0.5, rng, pre=0.005, damp=0.7, er=4)
        return reverb(out, ir, 0.06), dict(fout=0.2)
    return fn


def botijao_explosao(v: int):
    """Botijão (LPG cylinder) blowing up: valve hiss, the gas cloud catching (whoosh), a heavy
    boom echoing down the street, fireball roar, steel shell pieces clanging down, rubble;
    v1 has a short hiss, a bigger blast and shattering windows."""
    def fn(rng):
        sr = SR
        hiss_d = (0.9, 0.3)[v]
        n = ns(hiss_d + 6.0, sr)
        out = np.zeros(n)
        m = ns(hiss_d + 0.05, sr)
        h = sfilt(rng.standard_normal(m), sr, lambda f: m_hp(f, 1800, 2) * m_peak(f, 4200, 2.0, 6))
        h *= env_pts(m, sr, [(0, 0), (0.05, 0.4), (hiss_d, 1.0), (hiss_d + 0.05, 0.0)])
        h *= np.clip(1 + 0.2 * lfo_noise(rng, m, sr, 25, False), 0.3, None)
        add(out, 0, 0.16 * norm(h))
        tb = ns(hiss_d, sr)
        wh = G.whoosh(rng, sr, 1.4, [(0, 250), (0.15, 900), (1, 180)], [(0, 0), (0.08, 1), (0.35, 0.6), (1, 0)], 1.0)
        add(out, tb - ns(0.06, sr), 0.45 * norm(wh))
        p = dict(boom=(85, 26, (0.32, 0.42)[v]), tau=0.03, tau2=0.18, lpf=3500, crack=0.0009, mech=[], ring=None,
                 low=(2.0, 2.4)[v])
        dry = norm(G.gun_dry(rng, sr, p, 2.5))
        add(out, tb, dry)
        add(out, tb, 0.55 * norm(fftconv(dry, street_echo(rng, sr, 3.0))))
        mr = ns(3.0, sr)
        roar = lp(rng.standard_normal(mr), 700, sr, 4) * env_ad(mr, sr, 0.08, 0.9)
        roar *= np.clip(1 + 0.5 * lfo_noise(rng, mr, sr, 12, False), 0.1, None)
        roar += 0.25 * norm(crackle(rng, mr, sr, 300, env_ad(mr, sr, 0.05, 0.8), 1.6))
        add(out, tb + ns(0.02, sr), 0.35 * norm(roar))
        for k in range((7, 11)[v]):
            t0 = 0.25 + rng.exponential(0.6) + 0.1 * k
            f1 = G.loguni(rng, 500, 1800)
            modes = [(f1 * r * rng.uniform(.97, 1.03), rng.uniform(0.08, 0.35) / r ** 0.5, a)
                     for r, a in ((1.0, 1.0), (2.32, 0.6), (3.9, 0.4), (5.6, 0.25))]
            s = G.strike(sr, modes, 0.8, 0.0002, rng, noise=0.3)
            add(out, tb + ns(t0, sr), 0.3 * rng.uniform(0.4, 1.0) * np.exp(-t0 / 2.5) * norm(s))
        mg = ns(3.5, sr)
        gravel = sfilt(crackle(rng, mg, sr, 140, env_pts(mg, sr, [(0, 0), (0.3, 1), (1.5, 0.5), (3.5, 0)]), 1.8), sr,
                       lambda f: m_bp(f, 2500, 0.6))
        add(out, tb + ns(0.2, sr), 0.4 * norm(gravel))
        if v == 1:
            add(out, tb + ns(0.04, sr), 0.35 * norm(G.glass_shards(rng, sr, ns(2.5, sr), 40, 0.1, (0.3, 1.6))))
        return out, dict(limit=2.5)
    return fn


def orelhao_toque(rng):
    """Old public payphone (orelhão) ringing with the Brazilian cadence (1 s ring, 4 s pause):
    an electromechanical ringer whose clapper hits two small gongs alternately (25 Hz ringing
    current), inside a metal housing. 5 s seamless loop."""
    sr = SR
    L = 5.0
    n = ns(L, sr)
    gongs = []
    for f1 in (1180.0, 1430.0):
        gongs.append([(f1 * r * rng.uniform(.995, 1.005), d, a) for r, d, a in
                      ((1.0, 0.45, 1.0), (2.43, 0.28, 0.55), (3.95, 0.16, 0.35), (5.6, 0.09, 0.2), (7.3, 0.05, 0.12))])
    out = np.zeros(n)
    rate = 25.0
    for g, modes in enumerate(gongs):
        imp = np.zeros(n)
        for k in range(int(rate * 1.0)):
            t0 = 0.004 + (k + 0.5 * g) / rate + rng.normal(0, 0.0008)
            imp[ns(t0, sr)] += rng.uniform(0.8, 1.0) * (1 - 0.15 * math.exp(-k / 2))
        ir = G.strike(sr, modes, 1.6, 0.00012, rng, noise=0.2)
        out += circconv(imp, ir)
    rattle = crackle(rng, n, sr, 600, None, 1.5) * (tv(n, sr) < 1.02)
    out = norm(out) + 0.05 * norm(sfilt(rattle, sr, lambda f: m_bp(f, 3000, 0.7), circular=True))
    return sfilt(out, sr, lambda f: m_peak(f, 900, 2.0, 4) * m_peak(f, 2400, 3.0, 3) * m_hp(f, 300, 2) * m_lp(f, 7000, 2),
                 circular=True)


# =============================================================================
# AMBIENT: beach (stereo 22050 Hz, finished with gen_audio.finish_loop)
# =============================================================================

def gull_call(rng, sr: int) -> np.ndarray:
    """Distant gull 'kyow': harmonic call rising then falling, nasal formants, rough voice."""
    d = rng.uniform(0.28, 0.42)
    n = ns(d, sr)
    x = tv(n, sr) / d
    f0 = rng.uniform(1150, 1450)
    f = f0 * np.interp(x, [0, 0.25, 1], [0.8, 1.12, 0.78])
    ph = TAU * np.cumsum(f) / sr
    src = G.harmonics(ph, f, sr, 1.1, kmax=10) * np.clip(1 + 0.25 * lfo_noise(rng, n, sr, 45, False), 0.2, None)
    y = sfilt(src, sr, lambda fr: m_peak(fr, 2300, 2.0, 8) * m_peak(fr, 3800, 2.5, 5) * m_hp(fr, 900, 2))
    return norm(y * env_pts(n, sr, [(0, 0), (0.03, 1), (0.6 * d, 0.8), (d, 0)]))


def beach_loop(rng):
    """Sandy beach: distant surf bed, sets of breaking waves (build-up, crash, foam wash,
    backwash fizz through the sand), gusty sea wind and a few distant gulls. 60 s; every event
    wraps around and every filter is circular: seamless."""
    sr = SR
    L = 60.0
    n = ns(L, sr)
    tt = tv(n, sr)
    out = np.zeros((2, n))
    bed = sfilt(colored(rng, n, sr, -6.0, ch=2), sr, lambda f: m_lp(f, 450, 2) * m_hp(f, 30, 2), circular=True)
    bed *= 0.8 + 0.2 * plfo(n, sr, 1 / 15.0, rng.uniform(0, TAU))
    waves = np.zeros((2, n))
    t = rng.uniform(0, 2)
    while t < L - 1.0:
        size = rng.uniform(0.55, 1.0)
        pn = rng.uniform(-0.35, 0.35)
        mb = ns(1.8, sr)                                                   # build-up as the wave rises
        build = sfilt(rng.standard_normal(mb), sr, lambda f: m_bp(f, 500, 0.6)) * np.linspace(0, 1, mb) ** 2
        add(waves, ns(t - 1.8, sr), 0.25 * size * norm(build), pan(pn), wrap=True)
        mc = ns(1.6, sr)                                                   # the break
        crash = rng.standard_normal(mc) * env_ad(mc, sr, rng.uniform(0.12, 0.25), 0.45)
        crash = sfilt(crash, sr, lambda f: m_lp(f, 5000, 2) * m_hp(f, 60, 2) * m_peak(f, 120, 1.0, 4))
        add(waves, ns(t, sr), size * norm(crash), pan(pn), wrap=True)
        mw_ = ns(4.5, sr)                                                  # foam wash, wide
        for c in range(2):
            wash = rng.standard_normal(mw_) + 3.0 * crackle(rng, mw_, sr, 2500, None, 1.6)
            wash = sfilt(wash, sr, lambda f: m_hp(f, 900, 2) * m_lp(f, 7000, 2) * m_peak(f, 3000, 0.8, 3))
            wash *= env_pts(mw_, sr, [(0, 0), (0.5, 1), (1.4, 0.7), (4.5, 0)])
            add(waves[c], ns(t + 0.25, sr), 0.55 * size * norm(wash), 1.0, wrap=True)
        mbw = ns(2.6, sr)                                                  # backwash fizz, receding
        tb_ = tv(mbw, sr)
        back = crackle(rng, mbw, sr, 5000, None, 1.2) + 0.3 * rng.standard_normal(mbw)
        back = stft_filter(back, sr, lambda f, tm: m_glog(f, 4200 - 900 * np.clip(tm / 2.6, 0, 1), 0.9), nfft=512, hop=128)
        back *= env_pts(mbw, sr, [(0, 0), (0.6, 1), (2.6, 0)]) * np.clip(1 + 0.4 * lfo_noise(rng, mbw, sr, 6, False), 0, None)
        add(waves, ns(t + 3.2, sr), 0.3 * size * norm(back), pan(-pn), wrap=True)
        t += rng.uniform(6.5, 10.5)
    g = np.exp(0.4 * lfo_noise(rng, n, sr, 0.08, circular=True))
    wind = sfilt(colored(rng, n, sr, -3.0, ch=2), sr, lambda f: m_glog(f, 420, 1.4) + 0.3 * m_lp(f, 120), circular=True)
    wind *= g / g.mean()
    gulls = np.zeros((2, n))
    for t0 in (7.0, 22.5, 41.0, 52.5):
        pn = rng.uniform(-0.8, 0.8)
        tc = t0
        for _ in range(int(rng.integers(2, 5))):
            add(gulls, ns(tc, sr), rng.uniform(0.5, 1.0) * gull_call(rng, sr), pan(pn), wrap=True)
            tc += rng.uniform(0.35, 0.7)
    gulls = sfilt(gulls, sr, lambda f: m_lp(f, 3800, 2), circular=True)
    gulls = reverb(gulls, make_ir(sr, 1.6, rng, ch=2, pre=0.04, damp=0.7, er=3), 0.6, 0.6, circular=True)
    mix = 0.55 * nrms(bed) + 1.0 * nrms(waves) + 0.35 * nrms(wind) + 0.12 * norm(gulls) * rms(waves) / (rms(norm(gulls)) + 1e-9) * 0.25
    mix = reverb(mix, make_ir(sr, 1.2, rng, ch=2, pre=0.02, damp=0.7, er=2), 0.15, circular=True)
    return limit_circular(mix / peak(mix), sr, -4.0, look=0.01, hold=0.08)   # tame the crash peaks (bed level)


# =============================================================================
# Registry, manifest, verification, evidence images
# =============================================================================

# (relpath, kind, sr, fn, manifest section, manifest id)
#   kind: "music" (mastered to the music loudness), "sfx" (one-shot, peak -1 dBFS),
#         "sfx_loop" (seamless, peak -1 dBFS), "amb_loop" (seamless, gen_audio.finish_loop)
BR: list[tuple[str, str, int, object, str, str]] = []
EXTRA_IDS = {"ambient": {"moto_engine": "sfx/moto_engine_loop.wav"}}   # loops also usable with set_ambient


def breg(rel: str, kind: str, sr: int, section: str, sid: str):
    def deco(fn):
        BR.append((rel, kind, sr, fn, section, sid))
        return fn
    return deco


BR.append(("music/br_samba.wav", "music", SR_MUS, br_samba, "music", "br_samba"))
BR.append(("music/br_forro.wav", "music", SR_MUS, br_forro, "music", "br_forro"))
BR.append(("music/br_bossa.wav", "music", SR_MUS, br_bossa, "music", "br_bossa"))
BR.append(("music/br_axe.wav", "music", SR_MUS, br_axe, "music", "br_axe"))
BR.append(("music/br_tensao.wav", "music", SR_MUS, br_tensao, "music", "br_tensao"))
for _v in range(2):
    BR.append((f"sfx/rojao_{_v + 1}.wav", "sfx", SR, rojao(_v), "sfx", "rojao"))
    BR.append((f"sfx/apito_{_v + 1}.wav", "sfx", SR, apito(_v), "sfx", "apito"))
    BR.append((f"sfx/pandeiro_{_v + 1}.wav", "sfx", SR, pandeiro_groove(_v), "sfx", "pandeiro"))
BR.append(("sfx/trio_som_loop.wav", "sfx_loop", SR, trio_som, "sfx", "trio_som"))
for _v in range(3):
    BR.append((f"sfx/radio_estatica_{_v + 1}.wav", "sfx", SR, radio_estatica(_v), "sfx", "radio_estatica"))
for _v in range(2):
    BR.append((f"sfx/radio_vinheta_{_v + 1}.wav", "sfx", SR, radio_vinheta(_v), "sfx", "radio_vinheta"))
BR.append(("sfx/moto_engine_loop.wav", "amb_loop", SR, moto_engine_loop, "sfx", "moto_engine_loop"))
for _v in range(2):
    BR.append((f"sfx/moto_start_{_v + 1}.wav", "sfx", SR, moto_start(_v), "sfx", "moto_start"))
    BR.append((f"sfx/botijao_explosao_{_v + 1}.wav", "sfx", SR, botijao_explosao(_v), "sfx", "botijao_explosao"))
BR.append(("sfx/orelhao_toque_loop.wav", "sfx_loop", SR, orelhao_toque, "sfx", "orelhao_toque"))
BR.append(("ambient/beach_loop.wav", "amb_loop", SR, beach_loop, "ambient", "beach"))

LOOP_KINDS = ("music", "sfx_loop", "amb_loop")
MASTER_LOG: dict = {}


def render(rel: str, kind: str, sr: int, fn, ref_lufs: float):
    name = Path(rel).stem
    rng = G.rng_for(name)
    res = fn(rng)
    opts = {}
    if isinstance(res, tuple):
        res, opts = res
    if kind == "music":
        pre = res
        x = master_music(res, sr, ref_lufs)
        gr = 20 * math.log10(max(1e-9, float(np.max(np.abs(x)) / (np.max(np.abs(pre)) * dbg(ref_lufs - lufs_integrated(pre, sr))))))
        MASTER_LOG[rel] = gr
    elif kind == "sfx_loop":
        x = finish_sfx_loop(res, sr, opts.get("peak_db", -1.0))
    elif kind == "amb_loop":
        x = finish_loop(res, sr, peak_db=-6.0, rms_db=-20.0)
    else:
        x = finish_oneshot(res, sr, peak_db=-1.0, limit=opts.get("limit", 0.0), trim_db=opts.get("trim_db", -60.0),
                           fout=opts.get("fout", 0.03))
    write_wav(OUT / rel, x, sr, zlib.crc32(rel.encode()) ^ 0x5EED)


def add_ids(man: dict) -> dict:
    """Adds this script's ids to an audio.json manifest dict (sfx variations are lists)."""
    for sec in ("sfx", "ambient", "music"):
        man.setdefault(sec, {})
    for rel, kind, sr, fn, sec, sid in BR:
        if sec == "sfx":
            lst = man["sfx"].setdefault(sid, [])
            if rel not in lst:
                lst.append(rel)
            lst.sort(key=lambda r: [int(s) if s.isdigit() else s for s in re.split(r"(\d+)", r)])
        else:
            man[sec][sid] = rel
    for sec, ids in EXTRA_IDS.items():
        for sid, rel in ids.items():
            man[sec][sid] = rel
    return man


def write_manifest():
    path = OUT / "audio.json"
    man = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
    path.write_text(json.dumps(add_ids(man), indent=2) + "\n", encoding="utf-8")


def verify(only=None) -> bool:
    """Measures every file of this script: format, duration, LUFS, true peak, clipping, DC and
    (loops) the wrap-point seam. Prints a table; returns False on any failure."""
    ok = True
    print(f"{'file':36s} {'sr':>5s} ch {'dur':>6s} {'LUFS':>6s} {'TP':>6s} {'peak':>6s} {'DC':>7s}  notes")
    for rel, kind, sr, fn, sec, sid in BR:
        if only and not any(s in rel for s in only):
            continue
        p = OUT / rel
        if not p.exists():
            print(f"MISSING {rel}")
            ok = False
            continue
        x, fsr = read_wav(p)
        ch, n = x.shape
        want_ch = 2 if (kind == "music" or rel.startswith("ambient/")) else 1
        want_sr = SR_MUS if kind == "music" else SR
        lu = lufs_integrated(x, fsr)
        tp = true_peak_db(x, fsr, circular=kind in LOOP_KINDS)
        pk = 20 * math.log10(max(np.max(np.abs(x)), 1e-9))
        dc = float(np.max(np.abs(np.mean(x, axis=1))))
        clip = int(np.sum(np.abs(x) >= 0.99997))
        notes = []
        bad = fsr != want_sr or ch != want_ch or clip > 0 or not np.all(np.isfinite(x)) or dc > 0.002
        if kind in LOOP_KINDS:
            s = seam_stats(x)
            notes.append(f"seam {s['seam']:.5f} (p99.5 step {s['p995']:.5f}, near-seam max {s['local_max']:.5f})")
            bad |= not s["ok"]
        else:
            edge = float(max(np.abs(x[:, 0]).max(), np.abs(x[:, -1]).max()))
            notes.append(f"edges {edge:.5f}")
            bad |= edge > 0.01
        if kind == "music":
            notes.append(f"limiter GR {MASTER_LOG.get(rel, float('nan')):.1f} dB")
            bad |= tp > MUSIC_TP_CEIL + 0.05
        ok &= not bad
        print(f"{'!!' if bad else '  '}{rel:34s} {fsr:5d} {ch}  {n / fsr:6.2f} {lu:6.2f} {tp:6.2f} {pk:6.2f} {dc:7.5f}  {'; '.join(notes)}")
    print(f"verify {'OK' if ok else 'FAILED'}")
    return ok


def evidence_png(rel: str, out_png: Path, title: str = ""):
    """Waveform (per-channel min/max) over a log-frequency spectrogram, for eyeballing
    clipping, silences, DC and spectral balance."""
    from PIL import Image, ImageDraw
    x, sr = read_wav(OUT / rel)
    W, Hw, Hs = 1400, 260, 420
    img = Image.new("RGB", (W, Hw * x.shape[0] // 2 + Hs + 60), (18, 18, 22))
    d = ImageDraw.Draw(img)
    d.text((10, 6), title or rel, fill=(230, 230, 230))
    n = x.shape[1]
    cols = np.linspace(0, n, W + 1).astype(int)
    hh = (Hw * x.shape[0] // 2) // x.shape[0]
    for c in range(x.shape[0]):
        y0 = 30 + c * hh
        mid_ = y0 + hh // 2
        for db in (-6.0, -12.0):
            g = dbg(db) * (hh / 2 - 4)
            d.line([(0, mid_ - g), (W, mid_ - g)], fill=(70, 40, 40))
            d.line([(0, mid_ + g), (W, mid_ + g)], fill=(70, 40, 40))
        seg_max = np.maximum.reduceat(x[c], cols[:-1])
        seg_min = np.minimum.reduceat(x[c], cols[:-1])
        for i in range(W):
            d.line([(i, mid_ - seg_max[i] * (hh / 2 - 4)), (i, mid_ - seg_min[i] * (hh / 2 - 4))], fill=(120, 200, 255))
        d.text((W - 160, y0 + 2), f"ch{c}  -6/-12 dBFS lines", fill=(180, 120, 120))
    mono = x.mean(axis=0)
    nfft, hop = 2048, max(256, n // W)
    frames = (n - nfft) // hop
    idx = hop * np.arange(frames)[:, None] + np.arange(nfft)[None, :]
    S = np.abs(np.fft.rfft(mono[idx] * np.hanning(nfft), axis=1)) + 1e-9
    f = np.fft.rfftfreq(nfft, 1 / sr)
    fy = np.geomspace(30, sr / 2, Hs)
    Sl = np.stack([np.interp(fy, f, s) for s in S], axis=1)
    db = 20 * np.log10(Sl / Sl.max())
    v = np.clip((db + 90) / 90, 0, 1)
    rgb = np.stack([np.clip(1.5 * v - 0.2, 0, 1), np.clip(2 * v - 0.9, 0, 1) ** 0.8, np.clip(1 - 2 * np.abs(v - 0.35), 0, 1)], axis=-1)
    spec = Image.fromarray((rgb[::-1] * 255).astype(np.uint8)).resize((W, Hs))
    ys = 30 + Hw * x.shape[0] // 2 + 10
    img.paste(spec, (0, ys))
    for fr in (50, 100, 200, 500, 1000, 2000, 5000, 10000):
        if fr < sr / 2:
            yy = ys + Hs - 1 - int(np.log(fr / 30) / np.log((sr / 2) / 30) * (Hs - 1))
            d.line([(0, yy), (12, yy)], fill=(255, 255, 255))
            d.text((16, yy - 6), f"{fr} Hz", fill=(255, 255, 255))
    for s_ in range(0, int(n / sr) + 1, 10):
        xx = int(s_ * sr / n * W)
        d.line([(xx, ys + Hs), (xx, ys + Hs + 6)], fill=(255, 255, 255))
        d.text((xx + 2, ys + Hs + 6), f"{s_}s", fill=(200, 200, 200))
    out_png.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_png)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--only", nargs="*", help="render only files whose path contains any of these substrings")
    ap.add_argument("--verify", action="store_true", help="only measure existing files")
    ap.add_argument("--png", metavar="DIR", help="write waveform/spectrogram PNGs of the music (and loops) to DIR")
    ap.add_argument("--no-manifest", action="store_true", help="do not touch audio.json")
    args = ap.parse_args()
    if not args.verify:
        ref = reference_music_lufs()
        print(f"music loudness target: {ref:.2f} LUFS (mean of the existing music loops)")
        for rel, kind, sr, fn, sec, sid in BR:
            if args.only and not any(s in rel for s in args.only):
                continue
            t0 = time.time()
            render(rel, kind, sr, fn, ref)
            print(f"rendered {rel} ({time.time() - t0:.1f}s)", flush=True)
        if not args.no_manifest:
            write_manifest()
    ok = verify(args.only)
    if args.png:
        for rel, kind, sr, fn, sec, sid in BR:
            if kind in LOOP_KINDS and (not args.only or any(s in rel for s in args.only)) and (OUT / rel).exists():
                evidence_png(rel, Path(args.png) / f"v090_audio_{Path(rel).stem}.png", f"{rel}  ({sid})")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
