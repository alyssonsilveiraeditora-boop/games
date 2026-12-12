#!/usr/bin/env python3
"""Procedural audio generator for DEAD CITY – ÚLTIMO SOBREVIVENTE.

Every sound in ``assets/audio/`` is synthesised from scratch by this script with
numpy only: filtered noise, modal (resonator) synthesis, additive / wavetable /
FM / Karplus-Strong tones, a source-filter voice model with time-varying
formants for groans and grunts, waveshaping, and convolution reverb with
synthetic impulse responses. No samples, no downloads.

Determinism: every file gets its own RNG seeded from the CRC32 of its name, so a
re-run produces byte-identical WAVs (numpy's PCG64 is stable across versions).

Output formats
  * SFX / event one-shots: 16-bit PCM mono, 22050 Hz, peak -1 dBFS.
  * Ambient loops: 16-bit PCM, 22050 Hz, stereo for spatial beds (rain, wind,
    night, day, fire), mono for point sources (engine, generator, alarms, room
    tone, breath, heartbeat). Peak <= -6 dBFS with an RMS ceiling of -20 dBFS.
  * Music: 16-bit PCM stereo, 32000 Hz (keeps the set under the size budget),
    peak <= -6 dBFS. Loops are seamless: event tails are folded back onto the
    head, sustained tones use whole numbers of cycles over the loop, and reverb
    is applied by circular convolution.

Usage
    python3 tools/asset-pipeline/gen_audio.py              # render all + verify
    python3 tools/asset-pipeline/gen_audio.py --only gun_ zombie_groan
    python3 tools/asset-pipeline/gen_audio.py --verify     # verify existing files

Writes ``assets/audio/{sfx,ambient,music}/*.wav`` and ``assets/audio/audio.json``.
"""

from __future__ import annotations

import argparse
import json
import math
import re
import sys
import time
import wave
import zlib
from functools import lru_cache
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "audio"

SR = 22050       # SFX and ambience
SR_MUS = 32000   # music
TAU = 2.0 * np.pi


# =============================================================================
# Basic helpers
# =============================================================================

def rng_for(name: str) -> np.random.Generator:
    """Deterministic RNG for a sound name."""
    return np.random.default_rng(zlib.crc32(name.encode("utf-8")) & 0xFFFFFFFF)


def ns(sec: float, sr: int = SR) -> int:
    """Seconds -> sample count (at least 1)."""
    return max(1, int(round(sec * sr)))


def tv(n: int, sr: int = SR) -> np.ndarray:
    """Time vector in seconds."""
    return np.arange(n) / sr


def dbg(x: float) -> float:
    """dB -> linear gain."""
    return 10.0 ** (x / 20.0)


def nextpow2(n: int) -> int:
    return 1 << int(math.ceil(math.log2(max(2, n))))


def rms(x: np.ndarray) -> float:
    return float(np.sqrt(np.mean(np.square(x)) + 1e-20))


def peak(x: np.ndarray) -> float:
    return float(np.max(np.abs(x)) + 1e-20)


def norm(x: np.ndarray, pk: float = 1.0) -> np.ndarray:
    """Scale to a given peak."""
    return x * (pk / peak(x))


def nrms(x: np.ndarray) -> np.ndarray:
    """Scale to unit RMS."""
    return x / rms(x)


def loguni(rng, lo, hi, size=None):
    return np.exp(rng.uniform(np.log(lo), np.log(hi), size))


# =============================================================================
# Filtering
# =============================================================================

def fftconv(x: np.ndarray, h: np.ndarray) -> np.ndarray:
    """Linear convolution along the last axis (broadcasts channels)."""
    x = np.asarray(x, float)
    h = np.asarray(h, float)
    n = x.shape[-1] + h.shape[-1] - 1
    N = nextpow2(n)
    return np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(h, N), N)[..., :n]


def fold(h: np.ndarray, n: int) -> np.ndarray:
    """Wrap a signal onto length n (sum of all n-long segments) -> seamless loop."""
    h = np.asarray(h, float)
    m = h.shape[-1]
    if m <= n:
        pad = [(0, 0)] * (h.ndim - 1) + [(0, n - m)]
        return np.pad(h, pad)
    out = np.zeros(h.shape[:-1] + (n,))
    for i in range(0, m, n):
        seg = h[..., i:i + n]
        out[..., :seg.shape[-1]] += seg
    return out


def circconv(x: np.ndarray, h: np.ndarray) -> np.ndarray:
    """Circular convolution over the length of x (for loops)."""
    n = x.shape[-1]
    return np.fft.irfft(np.fft.rfft(x, axis=-1) * np.fft.rfft(fold(h, n), axis=-1), n, axis=-1)


def sfilt(x: np.ndarray, sr: int, H, circular: bool = False) -> np.ndarray:
    """Zero-phase spectral filter. H(freqs) -> magnitude. circular=True keeps loops seamless."""
    x = np.asarray(x, float)
    n = x.shape[-1]
    N = n if circular else nextpow2(n + ns(0.25, sr))
    f = np.fft.rfftfreq(N, 1.0 / sr)
    return np.fft.irfft(np.fft.rfft(x, N, axis=-1) * H(f), N, axis=-1)[..., :n]


# magnitude-response building blocks (f in Hz, arrays broadcast)
def m_lp(f, fc, order=2):
    return 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order))


def m_hp(f, fc, order=2):
    return 1.0 / np.sqrt(1.0 + (fc / np.maximum(f, 1e-3)) ** (2 * order))


def m_bp(f, fc, q):
    ff = np.maximum(f, 1e-3)
    return 1.0 / np.sqrt(1.0 + q * q * (ff / fc - fc / ff) ** 2)


def m_peak(f, fc, q, gain_db):
    return 1.0 + (dbg(gain_db) - 1.0) * m_bp(f, fc, q)


def m_glog(f, fc, width_oct):
    """Gaussian bump on a log-frequency axis."""
    return np.exp(-0.5 * (np.log2(np.maximum(f, 1.0) / fc) / width_oct) ** 2)


def m_tilt(f, db_per_oct, ref=1000.0):
    return (np.maximum(f, 20.0) / ref) ** (db_per_oct / 6.0206)


def bq_coefs(kind, f0, q, sr, gain_db=0.0):
    """RBJ cookbook biquad coefficients, normalised so a0 == 1."""
    f0 = float(np.clip(f0, 5.0, 0.49 * sr))
    w0 = TAU * f0 / sr
    cw, sw = math.cos(w0), math.sin(w0)
    al = sw / (2.0 * q)
    A = 10.0 ** (gain_db / 40.0)
    if kind == "lp":
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
        a = [1 + al, -2 * cw, 1 - al]
    elif kind == "hp":
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
        a = [1 + al, -2 * cw, 1 - al]
    elif kind == "bp":
        b = [al, 0.0, -al]
        a = [1 + al, -2 * cw, 1 - al]
    elif kind == "peak":
        b = [1 + al * A, -2 * cw, 1 - al * A]
        a = [1 + al / A, -2 * cw, 1 - al / A]
    elif kind == "notch":
        b = [1.0, -2 * cw, 1.0]
        a = [1 + al, -2 * cw, 1 - al]
    else:
        raise ValueError(kind)
    b = np.array(b) / a[0]
    a = np.array(a) / a[0]
    return b, a


def bq_ir(b, a, sr, maxlen=None):
    """Impulse response of a biquad, computed in closed form from its poles."""
    a1, a2 = a[1], a[2]
    disc = complex(a1 * a1 - 4 * a2)
    p1 = (-a1 + np.sqrt(disc)) / 2
    p2 = (-a1 - np.sqrt(disc)) / 2
    r = max(abs(p1), abs(p2))
    n = int(math.log(1e-7) / math.log(r)) + 3 if r < 0.999999 else 8 * sr
    n = int(np.clip(n, 8, maxlen or 4 * sr))
    k = np.arange(n)
    if abs(p1 - p2) < 1e-7:
        p = (p1 + p2) / 2
        g = ((k + 1) * p ** k).real
    else:
        g = ((p1 ** (k + 1) - p2 ** (k + 1)) / (p1 - p2)).real
    h = b[0] * g
    h[1:] += b[1] * g[:-1]
    h[2:] += b[2] * g[:-2]
    return h


def bq(x, kind, f0, q=0.7071, sr=SR, gain_db=0.0):
    """Causal biquad filter (applied by FFT convolution with its impulse response)."""
    b, a = bq_coefs(kind, f0, q, sr, gain_db)
    h = bq_ir(b, a, sr)
    return fftconv(x, h)[..., :np.shape(x)[-1]]


_BW_Q = {2: [0.7071], 4: [0.5412, 1.3066], 6: [0.5176, 0.7071, 1.9319]}


def lp(x, fc, sr=SR, poles=2):
    """Causal Butterworth low-pass."""
    h = np.array([1.0])
    for q in _BW_Q[poles]:
        b, a = bq_coefs("lp", fc, q, sr)
        h = np.convolve(h, bq_ir(b, a, sr))
    return fftconv(x, h)[..., :np.shape(x)[-1]]


def hp(x, fc, sr=SR, poles=2):
    """Causal Butterworth high-pass."""
    h = np.array([1.0])
    for q in _BW_Q[poles]:
        b, a = bq_coefs("hp", fc, q, sr)
        h = np.convolve(h, bq_ir(b, a, sr))
    return fftconv(x, h)[..., :np.shape(x)[-1]]


def bp(x, fc, q, sr=SR):
    return bq(x, "bp", fc, q, sr)


def stft_filter(x, sr, mask_fn, nfft=1024, hop=None, circular=False):
    """Time-varying filter: STFT -> multiply by mask_fn(freqs[1,F], times[T,1]) -> ISTFT.

    With circular=True the input is treated as periodic (seamless loops) and the
    mask receives times modulo the loop length.
    """
    hop = hop or nfft // 4
    R = nfft // hop
    x = np.asarray(x, float)
    n = len(x)
    pad = nfft
    if circular:
        reps = int(math.ceil((pad + hop) / n)) + 1
        big = np.tile(x, reps + 2)
        xp = np.concatenate([big[-pad:], x, big[:pad + hop]])
    else:
        xp = np.concatenate([np.zeros(pad), x, np.zeros(pad + hop)])
    extra = (-len(xp)) % hop
    xp = np.concatenate([xp, np.zeros(extra)])
    nfr = (len(xp) - nfft) // hop + 1
    w = np.sqrt(0.5 - 0.5 * np.cos(TAU * np.arange(nfft) / nfft))
    idx = hop * np.arange(nfr)[:, None] + np.arange(nfft)[None, :]
    X = np.fft.rfft(xp[idx] * w, axis=1)
    t = (hop * np.arange(nfr) + nfft / 2 - pad) / sr
    if circular:
        t = np.mod(t, n / sr)
    f = np.fft.rfftfreq(nfft, 1.0 / sr)
    M = mask_fn(f[None, :], t[:, None])
    Y = np.fft.irfft(X * M, nfft, axis=1) * w
    Yb = Y.reshape(nfr, R, hop)
    nb = len(xp) // hop
    yb = np.zeros((nb + R, hop))
    for r in range(R):
        yb[r:r + nfr] += Yb[:, r, :]
    y = yb.reshape(-1)[:len(xp)]
    # sqrt-hann^2 = hann; hann summed at hop nfft/R gives R/2
    y /= R / 2.0
    return y[pad:pad + n]


# =============================================================================
# Noise, control signals, envelopes
# =============================================================================

def white(rng, n, ch=None):
    return rng.standard_normal(n if ch is None else (ch, n))


def colored(rng, n, sr, slope_db_oct, ch=None):
    """Coloured noise via circular FFT shaping (so it loops seamlessly). Unit RMS."""
    w = white(rng, n, ch)
    y = sfilt(w, sr, lambda f: m_tilt(f, slope_db_oct) * m_hp(f, 15.0, 1), circular=True)
    return y / (np.std(y, axis=-1, keepdims=True) + 1e-12)


def lfo_noise(rng, n, sr, rate, circular=True):
    """Smooth random control signal (unit std) with bandwidth ~rate Hz."""
    w = rng.standard_normal(n)
    y = sfilt(w, sr, lambda f: np.exp(-0.5 * (f / rate) ** 2), circular=circular)
    s = y.std()
    return y / s if s > 0 else y


def step_noise(rng, n, sr, rate):
    """Piecewise-constant random values changing ~rate times per second."""
    m = int(n * rate / sr) + 2
    v = rng.standard_normal(m)
    return v[(np.arange(n) * rate / sr).astype(np.int64)]


def plfo(n, sr, hz, phase=0.0):
    """Sine LFO with a whole number of cycles over n samples (periodic)."""
    cyc = max(1, int(round(hz * n / sr)))
    return np.sin(TAU * cyc * np.arange(n) / n + phase)


def env_pts(n, sr, pts):
    """Piecewise-linear envelope from (time_s, value) points."""
    ts = [p[0] for p in pts]
    vs = [p[1] for p in pts]
    return np.interp(tv(n, sr), ts, vs)


def env_ad(n, sr, a, d, hold=0.0):
    """Smooth attack (sin^2) then exponential decay with time-constant d."""
    t = tv(n, sr)
    att = np.clip(t / max(a, 1e-6), 0, 1)
    att = np.sin(att * np.pi / 2) ** 2
    e = att * np.exp(-np.maximum(t - a - hold, 0) / max(d, 1e-6))
    k = max(2, n // 10)
    e[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2   # never end on a step
    return e


def env_bell(n, sr, center, width):
    t = tv(n, sr)
    return np.exp(-0.5 * ((t - center) / width) ** 2)


def fades(x, sr, fin=0.002, fout=0.02):
    n = x.shape[-1]
    w = np.ones(n)
    fi = min(ns(fin, sr), n // 4) if fin > 0 else 0
    fo = min(ns(fout, sr), n // 3) if fout > 0 else 0
    if fi > 1:
        w[:fi] = np.sin(np.linspace(0, np.pi / 2, fi)) ** 2
    if fo > 1:
        w[-fo:] = np.cos(np.linspace(0, np.pi / 2, fo)) ** 2
    return x * w


# =============================================================================
# Placement / scattering
# =============================================================================

def pan(p):
    """Constant-power pan gains for p in [-1, 1]."""
    a = (np.clip(p, -1, 1) + 1) * np.pi / 4
    return np.array([np.cos(a), np.sin(a)])


def add(buf, pos, sig, gain=1.0, wrap=False):
    """Mix sig into buf at sample pos. Mono sig into a stereo buf takes per-channel gains."""
    sig = np.asarray(sig, float)
    if buf.ndim == 2 and sig.ndim == 1:
        g = np.broadcast_to(np.asarray(gain, float), (buf.shape[0],))
        sig = g[:, None] * sig[None, :]
    else:
        sig = sig * gain
    n = buf.shape[-1]
    m = sig.shape[-1]
    pos = int(pos)
    if wrap:
        p = pos % n
        i = 0
        while i < m:
            k = min(m - i, n - p)
            buf[..., p:p + k] += sig[..., i:i + k]
            i += k
            p = 0
    else:
        s0 = max(pos, 0)
        e = min(n, pos + m)
        if e > s0:
            buf[..., s0:e] += sig[..., s0 - pos:e - pos]


def scatter(n, kernels, pos, amps, kidx, wrap=True):
    """Dense event scattering: per-kernel impulse trains convolved with each kernel.

    amps is (k,) for mono output or (C, k) for multichannel.
    """
    amps = np.asarray(amps, float)
    C = amps.shape[0] if amps.ndim == 2 else None
    out = np.zeros((C, n)) if C else np.zeros(n)
    pos = np.asarray(pos, np.int64)
    if wrap:
        pos = pos % n
        keep = np.ones(len(pos), bool)
    else:
        keep = (pos >= 0) & (pos < n)
    for j, ker in enumerate(kernels):
        sel = (kidx == j) & keep
        if not sel.any():
            continue
        imp = np.zeros_like(out)
        if C:
            for c in range(C):
                np.add.at(imp[c], pos[sel], amps[c, sel])
        else:
            np.add.at(imp, pos[sel], amps[sel])
        out += circconv(imp, ker) if wrap else fftconv(imp, ker)[..., :n]
    return out


def poisson_times(rng, rate, t0, t1):
    k = rng.poisson(max(rate * (t1 - t0), 0))
    return np.sort(rng.uniform(t0, t1, k))


# =============================================================================
# Synthesis building blocks
# =============================================================================

def modal(sr, dur, modes, rng=None):
    """Sum of exponentially decaying sinusoids [(freq, decay_s, amp), ...]."""
    n = ns(dur, sr)
    t = tv(n, sr)
    out = np.zeros(n)
    for f, d, a in modes:
        if f < 0.47 * sr:
            ph = rng.uniform(0, 0.3) if rng is not None else 0.0
            out += a * np.exp(-t / d) * np.sin(TAU * f * t + ph)
    k = max(2, n // 6)
    out[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2   # no truncation click
    return out


def strike(sr, modes, dur, width, rng=None, noise=0.0):
    """Modal resonator bank excited by a half-sine force pulse of the given width."""
    ir = modal(sr, dur, modes, rng)
    m = max(2, ns(width, sr))
    p = np.sin(np.pi * (np.arange(m) + 0.5) / m)
    if noise and rng is not None:
        p = p * (1 + noise * rng.standard_normal(m))
    return fftconv(p / p.sum(), ir)[:len(ir)]


def noise_burst(rng, sr, dur, attack, decay):
    n = ns(dur, sr)
    return rng.standard_normal(n) * env_ad(n, sr, attack, decay)


def crackle(rng, n, sr, rate, env=None, power=2.0):
    """Sparse random impulses (bipolar, heavy-tailed amplitudes)."""
    out = np.zeros(n)
    k = rng.poisson(rate * n / sr)
    if k:
        pos = rng.integers(0, n, k)
        np.add.at(out, pos, rng.choice([-1.0, 1.0], k) * rng.random(k) ** power)
    if env is not None:
        out *= env
    return out


def pulse_train(rng, rate, sr, amp_jit=0.0, rate_jit=0.0):
    """Impulses at a time-varying rate (Hz array)."""
    n = len(rate)
    r = rate * (1 + rate_jit * lfo_noise(rng, n, sr, 30.0, circular=False)) if rate_jit else rate
    ph = np.cumsum(np.maximum(r, 0) / sr)
    idx = np.nonzero(np.diff(np.floor(ph)) > 0)[0] + 1
    out = np.zeros(n)
    out[idx] = 1 + amp_jit * rng.standard_normal(len(idx))
    return out


def bubble(sr, f0, tau, rise=2.5, amp=1.0):
    """Minnaert-style bubble: decaying sine whose pitch rises."""
    m = ns(tau * 6, sr)
    t = tv(m, sr)
    f = f0 * (1 + rise * t / (tau * 6))
    s = np.sin(TAU * np.cumsum(f) / sr) * np.exp(-t / tau) * (1 - np.exp(-t / 0.0004))
    return amp * s


def bubbles(rng, n, sr, rate, f_lo, f_hi, t0=0.0, t1=None, tau=(0.004, 0.02), amp=1.0, rise=(1.0, 4.0)):
    out = np.zeros(n)
    t1 = n / sr if t1 is None else t1
    for t in poisson_times(rng, rate, t0, t1):
        b = bubble(sr, loguni(rng, f_lo, f_hi), rng.uniform(*tau), rng.uniform(*rise),
                   amp * rng.uniform(0.3, 1.0))
        add(out, ns(t, sr), b)
    return out


def sat(x, drive=2.0, asym=0.0):
    """Asymmetric tanh waveshaper (expects input around +-1)."""
    return (np.tanh(drive * x + asym) - math.tanh(asym)) / math.tanh(drive)


def harmonics(ph, f, sr, tilt, kmax=220, odd=False):
    """Band-limited additive source: sum_k k^-tilt sin(k*ph) with per-sample anti-aliasing."""
    K = int(min(kmax, 0.47 * sr / max(float(np.min(f)), 10.0)))
    out = np.zeros_like(ph)
    for k in range(1, K + 1, 2 if odd else 1):
        g = np.clip((0.46 * sr - k * f) / (0.03 * sr), 0.0, 1.0)
        if not g.any():
            break
        out += (k ** -tilt) * g * np.sin(k * ph)
    return out


def metal_click(rng, sr=SR, freqs=(2800, 4600, 7100), decay=0.008, dur=0.06, width=0.0002, ntrans=0.3):
    modes = [(f * rng.uniform(0.94, 1.06), decay * rng.uniform(0.6, 1.4), rng.uniform(0.5, 1.0) / (i + 1) ** 0.4)
             for i, f in enumerate(freqs)]
    s = norm(strike(sr, modes, dur, width, rng, noise=0.4))
    m = ns(0.003, sr)
    tr = hp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.0006), 3000, sr)
    s[:m] += ntrans * norm(tr)
    return s


def scrape(rng, sr, dur, fc=2500, q=0.8, grit=600, vel=None):
    """Friction / sliding noise with granular texture."""
    n = ns(dur, sr)
    v = vel if vel is not None else np.sin(np.pi * np.arange(n) / n) ** 1.5
    x = rng.standard_normal(n) * (0.6 + 0.4 * np.abs(lfo_noise(rng, n, sr, 120, False)))
    x += 2.0 * crackle(rng, n, sr, grit)
    return bp(x, fc, q, sr) * v


def make_ir(sr, rt60, rng, ch=1, pre=0.01, damp=0.5, er=6, er_span=0.05, er_gain=0.6, attack=0.006, lowcut=60.0):
    """Synthetic reverb IR: band-wise exponentially decaying noise + early reflections. Unit energy."""
    n = ns(pre + rt60 * 1.25, sr)
    t = tv(n, sr)
    noise = rng.standard_normal((ch, n))
    F = np.fft.rfft(noise, axis=-1)
    f = np.fft.rfftfreq(n, 1.0 / sr)
    bands = [
        (m_lp(f, 250, 4) * m_hp(f, lowcut, 2), 1.1),
        (m_hp(f, 250, 4) * m_lp(f, 1000, 4), 1.0),
        (m_hp(f, 1000, 4) * m_lp(f, 4000, 4), 1.0 - 0.45 * damp),
        (m_hp(f, 4000, 4), 1.0 - 0.8 * damp),
    ]
    tt = np.maximum(t - pre, 0)
    ir = np.zeros((ch, n))
    for m, k in bands:
        rt = max(0.04, rt60 * k)
        ir += np.fft.irfft(F * m, n, axis=-1) * 10.0 ** (-3.0 * tt / rt)
    ir *= (t >= pre) * (1 - np.exp(-tt / max(attack, 1e-4)))
    amp0 = math.sqrt(sr * 0.002)
    for c in range(ch):
        for _ in range(er):
            d = pre * 0.5 + rng.uniform(0.002, er_span)
            p = ns(d, sr)
            if p < n:
                ir[c, p] += er_gain * amp0 * rng.uniform(0.3, 1.0) * rng.choice([-1, 1]) * (1 - 0.5 * d / (er_span + pre))
    ir /= np.sqrt(np.sum(ir ** 2, axis=-1, keepdims=True)) + 1e-12
    return ir[0] if ch == 1 else ir


def reverb(x, ir, wet=0.3, dry=1.0, circular=False):
    x = np.asarray(x, float)
    w = circconv(x, ir) if circular else fftconv(x, ir)[..., :x.shape[-1]]
    if w.ndim == 2 and x.ndim == 1:
        return dry * x[None, :] + wet * w
    return dry * x + wet * w


def mix(*sigs):
    """Sum 1-D signals of different lengths (zero-padded to the longest)."""
    m = max(len(s) for s in sigs)
    out = np.zeros(m)
    for s in sigs:
        out[:len(s)] += s
    return out


def pad_tail(x, sec, sr=SR):
    return np.concatenate([x, np.zeros(x.shape[:-1] + (ns(sec, sr),))], axis=-1)


# =============================================================================
# Voice model (source-filter with time-varying formants)
# =============================================================================

VOWELS = {
    "a": (750, 1150, 2500, 3400, 4100),
    "aw": (600, 900, 2450, 3300, 4000),
    "o": (480, 820, 2450, 3300, 4000),
    "u": (330, 760, 2300, 3200, 4000),
    "uh": (620, 1200, 2450, 3350, 4050),
    "e": (500, 1800, 2500, 3400, 4100),
    "i": (290, 2250, 2950, 3550, 4200),
    "ae": (680, 1650, 2450, 3400, 4100),
    "er": (480, 1300, 1700, 3300, 4000),
    "n": (260, 1350, 2400, 3300, 4000),
    "h": (850, 1500, 2600, 3500, 4300),
}
BWS = np.array([90.0, 110.0, 160.0, 250.0, 320.0])


def formant_mask(track, fscale=1.0, bw=1.0):
    """track: [(time_s, vowel_key_or_tuple), ...] -> STFT mask function (cascade resonators)."""
    times = np.array([p[0] for p in track], float)
    Fs = np.array([VOWELS[p[1]] if isinstance(p[1], str) else p[1] for p in track], float)
    if len(times) == 1:
        times = np.array([0.0, 1e9])
        Fs = np.vstack([Fs, Fs])

    def mask(f, t):
        H = np.ones((t.shape[0], f.shape[1]))
        for i in range(5):
            Fi = np.interp(t[:, 0], times, Fs[:, i])[:, None] * fscale
            Bi = BWS[i] * bw
            H = H * (Fi ** 2 / np.sqrt((Fi ** 2 - f ** 2) ** 2 + (Bi * f) ** 2))
        return H
    return mask


def voice(rng, n, sr, f0, amp, track, *, fscale=1.0, bw=1.0, tilt=1.25, jitter=0.012, shimmer=0.06,
          sub=0.0, growl=0.0, rough=0.0, rough_rate=35.0, noise=0.08, fry=0.0, voiced=1.0,
          hpf=60.0, lpf=7000.0):
    """Glottal-ish additive source (+jitter, shimmer, fry, subharmonics, roughness, aspiration)
    shaped by a cascade of five moving formants."""
    f0 = np.broadcast_to(np.asarray(f0, float), (n,)).copy()
    fry = np.broadcast_to(np.asarray(fry, float), (n,))
    voiced = np.broadcast_to(np.asarray(voiced, float), (n,))
    noise = np.broadcast_to(np.asarray(noise, float), (n,))
    jit = jitter * lfo_noise(rng, n, sr, 30.0, circular=False)
    cyc = step_noise(rng, n, sr, max(float(f0.mean()), 20.0))
    f = np.clip(f0 * (1 + jit + 0.3 * fry * cyc), 16.0, 0.45 * sr)
    ph = TAU * np.cumsum(f) / sr
    src = harmonics(ph, f, sr, tilt)
    per = (ph / TAU).astype(np.int64)
    npers = int(per.max()) + 2
    shr = rng.standard_normal(npers)
    drop = rng.random(npers)
    sh = np.clip(1 + (shimmer + 0.7 * fry) * shr[per], 0.05, 2.5) * np.where(drop[per] < 0.2 * fry, 0.15, 1.0)
    src = src * sh
    if sub > 0:
        src = src * (1 + sub * np.cos(ph / 2 + rng.uniform(0, TAU)))
    if growl > 0:
        f2 = f * 0.5 * (1 + 0.03 * lfo_noise(rng, n, sr, 9.0, circular=False))
        ph2 = TAU * np.cumsum(f2) / sr
        g2 = harmonics(ph2, f2, sr, tilt + 0.15)
        src = src + growl * g2 * (rms(src) / rms(g2))
    if rough > 0:
        src = src * np.clip(1 + rough * lfo_noise(rng, n, sr, rough_rate, circular=False), 0, None)
    src = src / rms(src)
    nz = rng.standard_normal(n)
    puls = 0.3 + 0.7 * ((1 + np.cos(ph)) / 2) ** 3
    nz_mod = 1 - voiced * (1 - puls)
    exc = voiced * src + noise * nz * nz_mod * 2.0
    y = stft_filter(exc, sr, formant_mask(track, fscale, bw), nfft=1024, hop=128)
    y = sfilt(y, sr, lambda fr: m_hp(fr, hpf, 2) * m_lp(fr, lpf, 2))
    return y * amp


def contour(n, sr, dur, pts):
    """Normalised-time contour [(0..1, value)] -> array."""
    t = tv(n, sr) / dur
    return np.interp(t, [p[0] for p in pts], [p[1] for p in pts])


def track_s(track, dur):
    return [(p[0] * dur, p[1]) for p in track]


# =============================================================================
# Finishing / IO
# =============================================================================

def finish_oneshot(x, sr, peak_db=-1.0, fin=0.001, fout=0.03, trim_db=-60.0, hpf=25.0, limit=0.0, lead_trim=True):
    x = np.asarray(x, float)
    x = hp(x, hpf, sr, 2)
    if limit > 0:
        x = norm(x)
        x = np.tanh(limit * x) / math.tanh(limit)
    a = np.max(np.abs(x), axis=0) if x.ndim == 2 else np.abs(x)
    thr = a.max() * dbg(trim_db)
    nz = np.nonzero(a > thr)[0]
    start = max(0, nz[0] - ns(0.001, sr)) if lead_trim else 0
    end = min(len(a), nz[-1] + ns(0.01, sr))
    x = x[..., start:end]
    x = fades(x, sr, fin, fout)
    return norm(x, dbg(peak_db))


def finish_loop(x, sr, peak_db=-6.0, rms_db=-20.0, hpf=20.0):
    x = sfilt(x, sr, lambda f: m_hp(f, hpf, 2), circular=True)
    x = x - np.mean(x, axis=-1, keepdims=True)
    g = min(dbg(peak_db) / peak(x), dbg(rms_db) / rms(x))
    return x * g


def write_wav(path: Path, x: np.ndarray, sr: int, seed: int):
    x = np.asarray(x, float)
    if not np.all(np.isfinite(x)):
        raise ValueError(f"non-finite samples in {path.name}")
    data = x if x.ndim == 2 else x[None, :]
    r = np.random.default_rng(seed)
    d = (r.random(data.shape) - r.random(data.shape))  # TPDF dither, +-1 LSB
    q = np.clip(np.round(data * 32767.0 + d), -32768, 32767).astype("<i2")
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(data.shape[0])
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(q.T.reshape(-1).tobytes())


def read_wav(path: Path):
    with wave.open(str(path), "rb") as w:
        ch, sw, sr, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    a = np.frombuffer(raw, "<i2").astype(float) / 32768.0
    return a.reshape(-1, ch).T, sr


# =============================================================================
# Registry
# =============================================================================

REGISTRY: list[tuple[str, str, int, object]] = []   # (relpath, kind, sr, fn)


def reg(rel, kind="sfx", sr=SR):
    def deco(fn):
        REGISTRY.append((rel, kind, sr, fn))
        return fn
    return deco


def reg_fn(rel, fn, kind="sfx", sr=SR):
    REGISTRY.append((rel, kind, sr, fn))


# =============================================================================
# FOOTSTEPS
# =============================================================================

def footstep(surface, v):
    def fn(rng):
        sr = SR
        n = ns(0.9)
        out = np.zeros(n)
        heel = 0.01
        toe = heel + rng.uniform(0.045, 0.085)
        weight = rng.uniform(0.85, 1.1)
        if surface == "grass":
            for t0, g in ((heel, 1.0), (toe, rng.uniform(0.5, 0.75))):
                d = rng.uniform(0.09, 0.15)
                m = ns(d)
                e = env_ad(m, sr, 0.004, d / 3.0)
                imp = crackle(rng, m, sr, rng.uniform(900, 1500), power=1.5)
                crack = bq(hp(imp * e, 1500), "peak", rng.uniform(3500, 5000), 1.0, gain_db=6)
                swish = bp(rng.standard_normal(m) * e, rng.uniform(1600, 2600), 0.5)
                stem = 0.9 * norm(crack) + 0.45 * norm(swish)
                thump = np.sin(TAU * rng.uniform(55, 80) * tv(m)) * env_ad(m, sr, 0.003, 0.02)
                add(out, ns(t0), g * (stem + 0.45 * thump))
            ir = make_ir(sr, 0.35, rng, pre=0.005, damp=0.8, er=3)
            out = reverb(out, ir, 0.06)
        elif surface == "hard":
            for t0, g in ((heel, 1.0), (toe, rng.uniform(0.35, 0.6))):
                m = ns(0.25)
                t = tv(m)
                click = rng.standard_normal(m) * np.exp(-t / rng.uniform(0.0008, 0.0016))
                click = norm(bq(click, "bp", rng.uniform(2000, 3200), 1.1)) + 0.4 * norm(hp(click, 5000))
                f = rng.uniform(85, 110) + 70 * np.exp(-t / 0.01)
                thud = np.sin(TAU * np.cumsum(f) / sr) * env_ad(m, sr, 0.001, 0.016)
                knock = norm(bq(rng.standard_normal(m), "bp", rng.uniform(550, 850), 2.0)) * env_ad(m, sr, 0.0005, 0.012)
                grit = hp(crackle(rng, m, sr, 1800, env_ad(m, sr, 0.006, 0.03), 2.0), 3000)
                stem = 0.8 * click + 0.75 * thud + 0.45 * knock + 0.35 * norm(grit)
                add(out, ns(t0), g * stem)
            ir = make_ir(sr, 0.6, rng, pre=0.004, damp=0.6, er=5, er_span=0.03)
            out = reverb(out, ir, 0.1)
        else:  # wood
            modes = [(rng.uniform(95, 125), 0.07, 1.0), (rng.uniform(190, 240), 0.05, 0.6),
                     (rng.uniform(330, 420), 0.04, 0.45), (rng.uniform(560, 700), 0.03, 0.3),
                     (rng.uniform(900, 1200), 0.018, 0.22), (rng.uniform(1500, 1900), 0.01, 0.12)]
            for t0, g in ((heel, 1.0), (toe, rng.uniform(0.35, 0.55))):
                body = norm(strike(sr, modes, 0.35, rng.uniform(0.003, 0.005), rng, noise=0.3))
                m = ns(0.05)
                knock = norm(bq(rng.standard_normal(m), "bp", rng.uniform(1000, 1500), 1.2)) * np.exp(-tv(m) / 0.006)
                add(out, ns(t0), g * body)
                add(out, ns(t0), 0.35 * g * knock)
            if v == 3:
                # floorboard creak: stick-slip pulses through resonances
                m = ns(0.22)
                rate = 90 + 160 * np.sin(np.pi * np.arange(m) / m) ** 2
                imp = pulse_train(rng, rate, sr, amp_jit=0.3, rate_jit=0.15)
                cr = strike(sr, [(rng.uniform(600, 700), 0.02, 1.0), (rng.uniform(1100, 1300), 0.012, 0.7),
                                 (rng.uniform(1900, 2200), 0.008, 0.4)], 0.05, 0.0003, rng)
                creak = fftconv(imp, cr)[:m] * np.sin(np.pi * np.arange(m) / m)
                add(out, ns(toe + 0.02), 0.3 * norm(creak))
            ir = make_ir(sr, 0.5, rng, pre=0.003, damp=0.5, er=6, er_span=0.025)
            out = reverb(out, ir, 0.14)
        return out * weight
    return fn


for _s in ("grass", "hard", "wood"):
    for _v in (1, 2, 3):
        reg_fn(f"sfx/footstep_{_s}_{_v}.wav", footstep(_s, _v))


# =============================================================================
# ZOMBIES
# =============================================================================

def throat_post(rng, y, sr, drive=2.5, asym=0.25, room=0.07, wet_bubbles=0.0):
    y = norm(y)
    y = sat(y, drive, asym)
    y = sfilt(y, sr, lambda f: m_peak(f, 160, 0.8, 3) * m_peak(f, 3200, 1.2, -4) * m_lp(f, 6500, 2))
    if wet_bubbles > 0:
        b = bubbles(rng, len(y), sr, wet_bubbles, 180, 900, tau=(0.006, 0.02), amp=1.0)
        if peak(b) > 1e-6:
            y = norm(y) + 0.2 * norm(b)
    y = pad_tail(y, 0.4, sr)
    ir = make_ir(sr, 0.5, rng, pre=0.004, damp=0.6, er=5, er_span=0.03)
    return reverb(y, ir, room)


GROANS = [
    dict(dur=1.7, f0=64, f0c=[(0, .85), (.2, 1.08), (.6, 1.0), (.85, .8), (1, .55)],
         amp=[(0, 0), (.14, 1), (.6, .85), (.85, .6), (1, 0)], track=[(0, "uh"), (.45, "aw"), (1, "o")],
         sub=.5, growl=.35, rough=.55, noise=.28, fry=[(0, .1), (.7, .2), (1, .9)], fs=.84, bub=5),
    dict(dur=2.2, f0=52, f0c=[(0, .9), (.25, 1.12), (.5, 1.05), (.75, .92), (1, .6)],
         amp=[(0, 0), (.18, 1), (.45, .8), (.6, .95), (.88, .5), (1, 0)],
         track=[(0, "uh"), (.3, "a"), (.6, "aw"), (1, "u")],
         sub=.6, growl=.45, rough=.45, noise=.25, fry=[(0, .2), (.5, .15), (1, .8)], fs=.8, bub=4),
    dict(dur=1.25, f0=86, f0c=[(0, .8), (.25, 1.2), (.55, 1.1), (1, .7)],
         amp=[(0, 0), (.08, 1), (.6, .9), (1, 0)], track=[(0, "ae"), (.4, "a"), (1, "aw")],
         sub=.35, growl=.25, rough=.85, noise=.4, fry=[(0, .05), (1, .5)], fs=.9, bub=3),
    dict(dur=2.0, f0=70, f0c=[(0, 1.0), (.3, 1.05), (.55, .9), (.75, 1.02), (1, .7)],
         amp=[(0, 0), (.12, .9), (.4, 1), (.7, .75), (1, 0)], track=[(0, "er"), (.35, "uh"), (.7, "o"), (1, "u")],
         sub=.45, growl=.3, rough=.5, noise=.3, fry=[(0, .3), (.5, .3), (1, .7)], fs=.82, bub=14),
    dict(dur=2.25, f0=47, f0c=[(0, .95), (.2, 1.1), (.5, 1.0), (.8, .85), (1, .6)],
         amp=[(0, 0), (.25, 1), (.7, .8), (1, 0)], track=[(0, "o"), (.5, "aw"), (1, "u")],
         sub=.65, growl=.5, rough=.35, noise=.22, fry=[(0, .3), (.4, .25), (1, 1.0)], fs=.78, bub=3),
    dict(dur=1.05, f0=96, f0c=[(0, .75), (.15, 1.15), (.4, 1.05), (1, .65)],
         amp=[(0, 0), (.06, 1), (.5, .85), (.8, .5), (1, 0)], track=[(0, "uh"), (.6, "uh"), (1, "u")],
         sub=.4, growl=.3, rough=.7, noise=.35, fry=[(0, .1), (.6, .2), (1, .8)], fs=.88, bub=2),
]


def zombie_groan(i):
    def fn(rng):
        p = GROANS[i]
        sr = SR
        dur = p["dur"]
        n = ns(dur)
        f0 = p["f0"] * contour(n, sr, dur, p["f0c"]) * (1 + 0.035 * lfo_noise(rng, n, sr, 4.0, False))
        amp = contour(n, sr, dur, p["amp"]) * np.clip(1 + 0.25 * lfo_noise(rng, n, sr, 9.0, False), 0.2, None)
        fry = contour(n, sr, dur, p["fry"])
        y = voice(rng, n, sr, f0, amp, track_s(p["track"], dur), fscale=p["fs"], bw=1.5, tilt=1.15,
                  jitter=0.03, shimmer=0.14, sub=p["sub"], growl=p["growl"], rough=p["rough"],
                  rough_rate=rng.uniform(28, 45), noise=p["noise"] * (0.6 + 0.6 * fry), fry=fry)
        # throaty rasp layer: band-limited noise following the voice amplitude
        rasp = bp(rng.standard_normal(n), rng.uniform(900, 1400), 0.9) * amp * \
            np.clip(1 + 0.8 * lfo_noise(rng, n, sr, 40, False), 0, None)
        y = norm(y) + 0.18 * norm(rasp)
        return throat_post(rng, y, sr, drive=2.6, asym=0.3, room=0.08, wet_bubbles=p["bub"] / dur), dict(limit=1.6)
    return fn


for _i in range(6):
    reg_fn(f"sfx/zombie_groan_{_i + 1}.wav", zombie_groan(_i))


def zombie_alert(v):
    def fn(rng):
        sr = SR
        dur = [0.85, 0.75][v]
        n = ns(dur)
        t = tv(n) / dur
        on = 0.14 if v == 0 else 0.1
        f0 = np.where(t < on, 120, 0) + (t >= on) * np.interp(t, [on, on + .12, .45, 1], [150, 245, 210, 120] if v == 0 else [170, 260, 230, 140])
        f0 = np.maximum(f0, 100) * (1 + 0.05 * lfo_noise(rng, n, sr, 7, False))
        voiced = np.interp(t, [0, on - 0.02, on + 0.01, 1], [0, 0, 1, 1])
        amp = np.interp(t, [0, on * .6, on, on + .04, .7, 1], [0, .35, .4, 1, .7, 0])
        noise = np.interp(t, [0, on, on + .05, 1], [1.4, 1.2, .55, .5])
        track = [(0, "h"), (on * dur, "ae"), (0.4 * dur, "a"), (dur, "aw")]
        y = voice(rng, n, sr, f0, amp, track, fscale=.95, bw=1.6, tilt=1.0, jitter=.04, shimmer=.2,
                  sub=.45, growl=.3, rough=1.0, rough_rate=55, noise=noise, fry=.25, voiced=voiced, lpf=8000)
        return throat_post(rng, y, sr, drive=4.0, asym=0.35, room=0.09)
    return fn


for _v in range(2):
    reg_fn(f"sfx/zombie_alert_{_v + 1}.wav", zombie_alert(_v))


def whoosh(rng, sr, dur, f_pts, a_pts, width=0.7, tonal=0.0, noise_tilt=-1.5):
    """Moving band-pass noise (STFT). f_pts / a_pts are [(t_norm, value)]."""
    n = ns(dur, sr)
    x = colored(rng, n, sr, noise_tilt)
    ft = [p[0] * dur for p in f_pts]
    fv = [p[1] for p in f_pts]

    def mask(f, t):
        fc = np.interp(t, ft, fv)
        return m_glog(f, fc, width) + tonal * m_glog(f, fc * 1.02, 0.05)
    y = stft_filter(x, sr, mask, nfft=512, hop=64)
    return y * contour(n, sr, dur, a_pts)


def zombie_attack(v):
    def fn(rng):
        sr = SR
        dur = [0.75, 0.68, 0.82][v]
        n = ns(dur)
        t = tv(n) / dur
        f0 = np.interp(t, [0, .15, .5, 1], [[125, 190, 170, 105], [140, 210, 160, 100], [110, 175, 185, 95]][v])
        amp = np.interp(t, [0, .05, .55, .85, 1], [0, 1, .9, .4, 0])
        track = [(0, "ae"), (.35 * dur, "a"), (.8 * dur, "uh")]
        y = voice(rng, n, sr, f0 * (1 + .05 * lfo_noise(rng, n, sr, 9, False)), amp, track, fscale=.9, bw=1.7,
                  tilt=1.0, jitter=.05, shimmer=.22, sub=.5, growl=.35, rough=1.1, rough_rate=60, noise=.5, fry=.3)
        y = throat_post(rng, y, sr, drive=4.5, asym=0.35, room=0.06)
        out = np.zeros(len(y) + ns(0.1))
        add(out, 0, y)
        w = whoosh(rng, sr, 0.3, [(0, 500), (.5, 1400), (1, 600)], [(0, 0), (.5, 1), (1, 0)], 0.8)
        add(out, ns(0.05), 0.25 * norm(w))
        snap = metal_click(rng, sr, (2400, 3900, 6100), 0.004, 0.04, 0.0004, 0.6)
        snap = bq(snap, "peak", 1800, 1.0, sr, 6)
        add(out, ns(dur * 0.78), 0.45 * norm(snap))
        if v == 2:
            add(out, ns(dur * 0.78 + 0.07), 0.3 * norm(snap))
        return out
    return fn


for _v in range(3):
    reg_fn(f"sfx/zombie_attack_{_v + 1}.wav", zombie_attack(_v))


def body_fall(rng, sr=SR, weight=1.0):
    m = ns(0.6)
    t = tv(m)
    f = 55 + 40 * np.exp(-t / 0.02)
    th = np.sin(TAU * np.cumsum(f) / sr) * env_ad(m, sr, 0.002, 0.07)
    nb = lp(rng.standard_normal(m), 500) * env_ad(m, sr, 0.002, 0.05)
    cloth = bp(rng.standard_normal(m), 1800, 0.6) * env_ad(m, sr, 0.01, 0.06)
    out = norm(th) + 0.6 * norm(nb) + 0.25 * norm(cloth)
    second = np.zeros(m)
    add(second, ns(rng.uniform(0.09, 0.14)), 0.45 * out[:ns(0.3)])
    return weight * (out + second)


def zombie_death(v):
    def fn(rng):
        sr = SR
        dur = [1.9, 1.45][v]
        n = ns(dur)
        t = tv(n) / dur
        if v == 0:
            f0 = np.interp(t, [0, .15, .5, .8, 1], [95, 118, 85, 55, 40])
            amp = np.interp(t, [0, .06, .3, .7, 1], [0, 1, .85, .45, 0])
            track = [(0, "a"), (.4 * dur, "aw"), (.8 * dur, "u")]
            fry = np.interp(t, [0, .45, 1], [.15, .4, 1.0])
        else:
            f0 = np.interp(t, [0, .12, .35, 1], [150, 190, 120, 50])
            amp = np.interp(t, [0, .04, .3, .6, 1], [0, 1, .8, .35, 0])
            track = [(0, "ae"), (.3 * dur, "a"), (.7 * dur, "o")]
            fry = np.interp(t, [0, .3, 1], [.1, .3, .9])
        y = voice(rng, n, sr, f0 * (1 + .04 * lfo_noise(rng, n, sr, 6, False)), amp, track, fscale=.86, bw=1.6,
                  tilt=1.1, jitter=.04, shimmer=.18, sub=.5, growl=.35, rough=.8, rough_rate=40,
                  noise=.3 + .4 * t, fry=fry)
        gurg = bubbles(rng, n, sr, 30, 200, 700, t0=dur * .45, t1=dur * .95, tau=(0.008, 0.025))
        y = norm(y) + 0.3 * norm(gurg) * env_pts(n, sr, [(0, 0), (dur * .5, 1), (dur, .3)])
        y = throat_post(rng, y, sr, drive=3.0, asym=0.3, room=0.08)
        out = np.zeros(len(y) + ns(0.8))
        add(out, 0, y)
        add(out, ns(dur * (0.72 if v == 0 else 0.68)), 0.75 * norm(body_fall(rng, sr)))
        return out
    return fn


for _v in range(2):
    reg_fn(f"sfx/zombie_death_{_v + 1}.wav", zombie_death(_v))


def door_modes(rng, scale=1.0, damp=1.0):
    base = [72, 118, 165, 236, 318, 447, 590, 812, 1080, 1460, 1900, 2600]
    dec = [0.14, 0.12, 0.1, 0.085, 0.075, 0.06, 0.05, 0.04, 0.03, 0.022, 0.016, 0.011]
    amp = [1.0, 0.8, 0.75, 0.6, 0.5, 0.42, 0.33, 0.26, 0.18, 0.12, 0.08, 0.05]
    return [(f * scale * rng.uniform(0.95, 1.05), d * damp, a * rng.uniform(0.6, 1.2)) for f, d, a in zip(base, dec, amp)]


def wood_impact(rng, sr, width, scale=1.0, damp=1.0, rattle=4, low=1.0):
    modes = door_modes(rng, scale, damp)
    body = norm(strike(sr, modes, 0.9, width, rng, noise=0.3))
    m = len(body)
    t = tv(m)
    thump = np.sin(TAU * np.cumsum(50 + 45 * np.exp(-t / 0.015)) / sr) * env_ad(m, sr, 0.002, 0.05)
    tap = bp(rng.standard_normal(m), 1600, 0.8) * np.exp(-t / 0.004)
    out = body + 0.5 * low * norm(thump) + 0.25 * norm(tap)
    for _ in range(rattle):
        c = metal_click(rng, sr, (rng.uniform(1800, 2600), rng.uniform(3800, 4800), rng.uniform(6000, 7500)),
                        0.006, 0.04, 0.0003, 0.4)
        add(out, ns(rng.uniform(0.02, 0.16)), rng.uniform(0.06, 0.16) * c)
    return out


def zombie_bash(v):
    def fn(rng):
        sr = SR
        out = np.zeros(ns(1.8))
        if v == 0:
            add(out, 0, wood_impact(rng, sr, 0.005, rattle=5))
        elif v == 1:
            h = wood_impact(rng, sr, 0.014, scale=0.92, damp=1.2, rattle=7, low=1.6)
            add(out, 0, h)
            add(out, ns(0.012), 0.3 * wood_impact(rng, sr, 0.003, scale=1.3, damp=0.5, rattle=0))
        else:
            add(out, 0, wood_impact(rng, sr, 0.006, rattle=3))
            add(out, ns(rng.uniform(0.15, 0.19)), 0.8 * wood_impact(rng, sr, 0.005, scale=1.03, rattle=4))
        out = sfilt(out, sr, lambda f: m_lp(f, 4500, 2))
        ir = make_ir(sr, 0.7, rng, pre=0.005, damp=0.6, er=6, er_span=0.035)
        return reverb(out, ir, 0.16)
    return fn


for _v in range(3):
    reg_fn(f"sfx/zombie_bash_{_v + 1}.wav", zombie_bash(_v))


def squelch(rng, sr, dur, f_hi=1400, f_lo=300):
    n = ns(dur, sr)
    x = rng.standard_normal(n)

    def mask(f, t):
        fc = f_lo + (f_hi - f_lo) * np.exp(-np.maximum(t, 0) / (dur * 0.35))
        return m_bp(f, fc, 3.0) + 0.3 * m_lp(f, 400)
    y = stft_filter(x, sr, mask, nfft=256, hop=32)
    return y * env_ad(n, sr, 0.006, dur * 0.3)


@reg("sfx/zombie_eat_1.wav")
def zombie_eat(rng):
    sr = SR
    dur = 3.0
    n = ns(dur)
    out = np.zeros(n + ns(0.5))
    # tearing flesh
    for t0, d in ((0.12, 0.38), (1.55, 0.3)):
        m = ns(d)
        e = env_pts(m, sr, [(0, 0), (d * .2, 1), (d * .7, .6), (d, 0)])
        tear = crackle(rng, m, sr, 3500, e, 1.2) + 0.15 * rng.standard_normal(m) * e
        tear = bq(bp(tear, 1700, 0.7), "peak", 700, 1.0, sr, 6)
        add(out, ns(t0), 0.7 * norm(tear))
    # squelches
    for t0 in (0.05, 0.42, 0.9, 1.25, 1.95, 2.3, 2.65):
        s = squelch(rng, sr, rng.uniform(0.08, 0.18), rng.uniform(900, 1800), rng.uniform(200, 400))
        add(out, ns(t0 + rng.uniform(-.03, .03)), rng.uniform(0.5, 0.9) * norm(s))
    # chewing grunts (muffled, closed mouth)
    for t0, d in ((0.6, 0.35), (2.05, 0.45)):
        m = ns(d)
        f0 = 70 * np.interp(tv(m) / d, [0, .4, 1], [.9, 1.1, .8])
        amp = env_pts(m, sr, [(0, 0), (d * .2, 1), (d, 0)])
        g = voice(rng, m, sr, f0, amp, [(0, "n"), (d, "u")], fscale=.85, bw=1.6, sub=.5, growl=.3, rough=.6,
                  noise=.3, fry=.5)
        add(out, ns(t0), 0.45 * norm(sat(norm(g), 2.5, 0.2)))
    out += 0.35 * norm(bubbles(rng, len(out), sr, 25, 250, 1100, tau=(0.004, 0.012)))
    out = sfilt(out, sr, lambda f: m_lp(f, 6000, 2))
    ir = make_ir(sr, 0.45, rng, pre=0.004, damp=0.6, er=4)
    return reverb(out, ir, 0.08)


# =============================================================================
# COMBAT
# =============================================================================

@reg("sfx/swing_1.wav")
def swing_1(rng):
    w = whoosh(rng, SR, 0.3, [(0, 700), (.45, 2600), (1, 900)], [(0, 0), (.45, 1), (.7, .45), (1, 0)], 0.65)
    return np.concatenate([w, np.zeros(ns(0.05))])


@reg("sfx/swing_2.wav")
def swing_2(rng):
    w = whoosh(rng, SR, 0.45, [(0, 300), (.5, 1250), (1, 380)], [(0, 0), (.5, 1), (.75, .35), (1, 0)], 0.55, tonal=0.5)
    low = lp(rng.standard_normal(len(w)), 250) * contour(len(w), SR, 0.45, [(0, 0), (.5, 1), (1, 0)])
    return np.concatenate([norm(w) + 0.35 * norm(low), np.zeros(ns(0.05))])


def hit_blunt(v):
    def fn(rng):
        sr = SR
        n = ns(0.8)
        t = tv(n)
        out = np.zeros(n)
        f = [75, 66, 58][v] + [90, 110, 120][v] * np.exp(-t / 0.012)
        thud = np.sin(TAU * np.cumsum(f) / sr) * env_ad(n, sr, 0.001, [0.028, 0.033, 0.04][v])
        flesh = lp(rng.standard_normal(n), [900, 750, 650][v]) * env_ad(n, sr, 0.0008, 0.03)
        slap = hp(rng.standard_normal(n), 2000) * env_ad(n, sr, 0.0003, 0.007)
        out += 0.8 * norm(thud) + 0.9 * norm(flesh) + 0.35 * norm(slap)
        bone = crackle(rng, ns(0.03), sr, [180, 300, 400][v], power=1.0)
        bone = bq(bp(bone, 2200, 0.8), "peak", 1200, 1.5, sr, 6)
        add(out, ns(0.004), [0.35, 0.55, 0.65][v] * norm(bone))
        if v == 2:
            sq = squelch(rng, sr, 0.16, 1500, 350)
            add(out, ns(0.01), 0.45 * norm(sq))
        out = sat(norm(out), 2.2, 0.1)
        ir = make_ir(sr, 0.4, rng, pre=0.003, damp=0.6, er=4)
        return reverb(out, ir, 0.06)
    return fn


for _v in range(3):
    reg_fn(f"sfx/hit_blunt_{_v + 1}.wav", hit_blunt(_v))


def hit_blade(v):
    def fn(rng):
        sr = SR
        n = ns(0.7)
        t = tv(n)
        out = np.zeros(n)
        ring = metal_click(rng, sr, (rng.uniform(3200, 3800), rng.uniform(5200, 6000), rng.uniform(7600, 8600)),
                           [0.03, 0.05][v], 0.3, 0.0002, 0.5)
        add(out, 0, 0.3 * ring)
        x = rng.standard_normal(ns(0.2))

        def mask(f, tt):
            fc = 900 + 2200 * np.exp(-np.maximum(tt, 0) / 0.04)
            return m_bp(f, fc, 1.5)
        slice_ = stft_filter(x, sr, mask, nfft=256, hop=32) * env_ad(len(x), sr, 0.002, 0.05)
        add(out, ns(0.002), 0.8 * norm(slice_))
        sq = squelch(rng, sr, [0.14, 0.2][v], 1300, 300)
        add(out, ns(0.012), 0.6 * norm(sq))
        thud = np.sin(TAU * np.cumsum(70 + 60 * np.exp(-t / 0.02)) / sr) * env_ad(n, sr, 0.001, 0.04)
        out += 0.45 * norm(thud)
        out = sat(norm(out), 1.8)
        ir = make_ir(sr, 0.4, rng, pre=0.003, damp=0.6, er=4)
        return reverb(out, ir, 0.06)
    return fn


for _v in range(2):
    reg_fn(f"sfx/hit_blade_{_v + 1}.wav", hit_blade(_v))


@reg("sfx/push_1.wav")
def push_1(rng):
    sr = SR
    n = ns(0.6)
    t = tv(n)
    out = np.zeros(n)
    w = whoosh(rng, sr, 0.2, [(0, 600), (.6, 1500), (1, 800)], [(0, 0), (.6, 1), (1, 0)], 0.8)
    add(out, 0, 0.5 * norm(w))
    m = ns(0.4)
    tt = tv(m)
    thud = np.sin(TAU * np.cumsum(75 + 50 * np.exp(-tt / 0.02)) / sr) * env_ad(m, sr, 0.003, 0.05)
    muff = lp(rng.standard_normal(m), 600) * env_ad(m, sr, 0.004, 0.04)
    cloth = bp(rng.standard_normal(m), 2200, 0.6) * env_ad(m, sr, 0.005, 0.07)
    add(out, ns(0.13), norm(thud) + 0.7 * norm(muff) + 0.4 * norm(cloth))
    return out


# --- guns ---------------------------------------------------------------------

GUNS = {
    "pistol": dict(dur=1.7, boom=(160, 52, 0.05), tau=0.012, tau2=0.05, lpf=4500, crack=0.0004, rt=1.5,
                   echoes=[(0.11, 0.4), (0.24, 0.25), (0.39, 0.15), (0.62, 0.08)], mech=[(0.03, 0.25), (0.065, 0.35)],
                   ring=None, wet=0.5, low=1.0),
    "revolver": dict(dur=2.1, boom=(130, 44, 0.07), tau=0.016, tau2=0.075, lpf=3800, crack=0.0005, rt=1.9,
                     echoes=[(0.13, 0.4), (0.28, 0.28), (0.45, 0.17), (0.75, 0.1)], mech=[],
                     ring=[(1150, 0.07, 1.0), (2650, 0.05, 0.6), (3900, 0.035, 0.4)], wet=0.55, low=1.2),
    "shotgun": dict(dur=2.7, boom=(110, 36, 0.11), tau=0.022, tau2=0.12, lpf=3000, crack=0.0008, rt=2.3,
                    echoes=[(0.15, 0.45), (0.33, 0.3), (0.55, 0.2), (0.9, 0.12)], mech=[],
                    ring=None, wet=0.6, low=1.6),
    "rifle": dict(dur=2.9, boom=(140, 46, 0.07), tau=0.01, tau2=0.07, lpf=6000, crack=0.00025, rt=2.6,
                  echoes=[(0.2, 0.45), (0.46, 0.3), (0.8, 0.2), (1.2, 0.1)], mech=[(0.09, 0.2)],
                  ring=None, wet=0.6, low=1.2, supersonic=True),
    # v0.3 automatics: short, punchy single shots (the game repeats them per round fired)
    "smg": dict(dur=1.2, boom=(170, 56, 0.04), tau=0.009, tau2=0.035, lpf=5000, crack=0.0003, rt=1.2,
                echoes=[(0.1, 0.35), (0.22, 0.2), (0.36, 0.1)], mech=[(0.025, 0.3)],
                ring=None, wet=0.45, low=0.9),
    "assault": dict(dur=2.2, boom=(150, 50, 0.055), tau=0.009, tau2=0.05, lpf=6500, crack=0.0002, rt=2.0,
                    echoes=[(0.16, 0.4), (0.38, 0.25), (0.66, 0.15)], mech=[(0.04, 0.25)],
                    ring=None, wet=0.55, low=1.1, supersonic=True),
}


def urban_tail_ir(rng, sr, rt, echoes):
    """Street-canyon tail: diffuse decay plus smeared building reflections (clusters of taps)."""
    ir = make_ir(sr, rt, rng, pre=0.03, damp=0.85, er=0, attack=0.05)
    for d, g in echoes:
        for j in range(int(rng.integers(3, 6))):
            m = ns(0.05, sr)
            sm = rng.standard_normal(m) * np.exp(-tv(m, sr) / rng.uniform(0.006, 0.015))
            add(ir, ns(d + rng.uniform(0, 0.045), sr), g * 0.2 * rng.uniform(0.4, 1.0) * sm)
    ir = lp(ir, 1900, sr, 4)
    return ir / np.sqrt(np.sum(ir ** 2))


def gun_dry(rng, sr, p, dur):
    n = ns(dur, sr)
    t = tv(n, sr)
    dry = np.zeros(n)
    w = max(3, ns(p["crack"], sr))
    nwave = np.concatenate([np.linspace(1, -1, w), [0.0]])
    off = 0
    if p.get("supersonic"):
        sc = hp(rng.standard_normal(ns(0.004, sr)) * np.exp(-tv(ns(0.004, sr), sr) / 0.0006), 2500, sr)
        add(dry, 0, 0.9 * nwave)
        add(dry, 0, 0.5 * norm(sc))
        off = ns(0.006, sr)
    else:
        add(dry, 0, 0.8 * nwave)
    tb = np.maximum(t - off / sr, 0)
    blast = rng.standard_normal(n) * (np.exp(-tb / p["tau"]) + 0.35 * np.exp(-tb / p["tau2"])) * (t >= off / sr)
    blast = blast * (1 - np.exp(-tb / 0.0003))
    blast = lp(blast, p["lpf"], sr, 4)
    blast = bq(blast, "peak", 260, 1.2, sr, 6)
    f0, f1, btau = p["boom"]
    freq = f1 + (f0 - f1) * np.exp(-tb / 0.02)
    boom = np.sin(TAU * np.cumsum(freq) / sr) * np.exp(-tb / btau) * (1 - np.exp(-tb / 0.0015)) * (t >= off / sr)
    dry += 0.9 * norm(blast) + 0.9 * p["low"] * norm(boom)
    dry = sat(norm(dry), 3.0, 0.05)
    if p.get("ring"):
        ring = modal(sr, 0.4, [(f * rng.uniform(.97, 1.03), d, a) for f, d, a in p["ring"]])
        add(dry, ns(0.002, sr), 0.08 * norm(ring))
    for tm, g in p["mech"]:
        c = metal_click(rng, sr, (rng.uniform(2200, 2800), rng.uniform(4000, 4800), rng.uniform(6200, 7400)), 0.01, 0.06)
        add(dry, ns(tm, sr), g * c)
    return dry


def gun(kind):
    def fn(rng):
        sr = SR
        p = GUNS[kind]
        dry = gun_dry(rng, sr, p, p["dur"])
        ir = urban_tail_ir(rng, sr, p["rt"], p["echoes"])
        tail = fftconv(dry, ir)[:len(dry)]
        out = dry + p["wet"] * norm(tail) * 0.55
        return out, dict(limit=2.2)
    return fn


for _k in GUNS:
    reg_fn(f"sfx/gun_{_k}.wav", gun(_k))


@reg("sfx/gun_crossbow.wav")
def gun_crossbow(rng):
    """Crossbow release: trigger click, string twang (damped low modes) and a short whoosh."""
    sr = SR
    out = np.zeros(ns(0.7))
    add(out, 0, 0.5 * metal_click(rng, sr, (2100, 3600, 5400), 0.008, 0.05, 0.0003, 0.4))
    m = ns(0.45)
    t = tv(m)
    f0 = rng.uniform(118, 126)
    tw = sum(a * np.sin(TAU * f0 * k * t * (1 + 0.004 * k)) * np.exp(-t / (0.11 / k ** 0.5))
             for k, a in ((1, 1.0), (2, 0.55), (3, 0.35), (4, 0.2), (5, 0.12)))
    tw = tw * (1 - np.exp(-t / 0.0015))
    add(out, ns(0.004), 0.8 * norm(tw))
    w = bp(rng.standard_normal(ns(0.18)), 1800, 0.7) * env_ad(ns(0.18), sr, 0.01, 0.08)
    add(out, ns(0.01), 0.3 * norm(w))
    m2 = ns(0.12)
    thump = np.sin(TAU * 80 * tv(m2)) * env_ad(m2, sr, 0.001, 0.03)
    add(out, ns(0.003), 0.4 * thump)
    ir = make_ir(sr, 0.5, rng, pre=0.004, damp=0.6, er=4)
    return reverb(out, ir, 0.08)


@reg("sfx/gun_empty.wav")
def gun_empty(rng):
    sr = SR
    out = np.zeros(ns(0.3))
    add(out, 0, 0.6 * metal_click(rng, sr, (3200, 5100, 7400), 0.006, 0.05, 0.0002, 0.5))
    c2 = metal_click(rng, sr, (2500, 4300, 6800), 0.008, 0.06, 0.0002, 0.6)
    m = ns(0.05)
    thump = np.sin(TAU * 420 * tv(m)) * env_ad(m, sr, 0.0005, 0.006)
    add(out, ns(0.028), c2)
    add(out, ns(0.028), 0.3 * thump)
    ir = make_ir(sr, 0.3, rng, pre=0.002, damp=0.6, er=3)
    return reverb(out, ir, 0.05)


@reg("sfx/reload_pistol.wav")
def reload_pistol(rng):
    sr = SR
    out = np.zeros(ns(1.7))
    add(out, ns(0.02), 0.45 * metal_click(rng, sr, (2600, 4300, 6600), 0.006))
    add(out, ns(0.06), 0.35 * norm(scrape(rng, sr, 0.2, 2600, 1.0, 400)))
    add(out, ns(0.55), 0.3 * norm(scrape(rng, sr, 0.12, 2300, 1.0, 400)))
    seat = metal_click(rng, sr, (1900, 3400, 5600), 0.012, 0.08, 0.0003, 0.6)
    m = ns(0.08)
    thunk = np.sin(TAU * 260 * tv(m)) * env_ad(m, sr, 0.0005, 0.01)
    add(out, ns(0.68), 0.9 * seat + 0.4 * thunk)
    add(out, ns(1.0), 0.35 * norm(scrape(rng, sr, 0.07, 3000, 1.0, 600)))
    add(out, ns(1.07), 0.55 * metal_click(rng, sr, (2400, 4100, 6900), 0.01))
    rel = metal_click(rng, sr, (2100, 3700, 5900), 0.02, 0.15, 0.0002, 0.7)
    ting = modal(sr, 0.25, [(rng.uniform(4300, 4700), 0.08, 1.0), (rng.uniform(7200, 7800), 0.05, 0.5)])
    add(out, ns(1.2), mix(rel, 0.12 * norm(ting)))
    ir = make_ir(sr, 0.35, rng, pre=0.002, damp=0.6, er=4)
    return reverb(out, ir, 0.06)


@reg("sfx/reload_shotgun.wav")
def reload_shotgun(rng):
    sr = SR
    out = np.zeros(ns(1.7))
    for t0 in (0.02, 0.42):
        add(out, ns(t0), 0.35 * norm(scrape(rng, sr, 0.12, 1800, 0.9, 300)))
        click = metal_click(rng, sr, (1700, 3100, 5200), 0.009, 0.06, 0.0004, 0.5)
        m = ns(0.06)
        plast = lp(rng.standard_normal(m), 1500) * np.exp(-tv(m) / 0.006)
        add(out, ns(t0 + 0.11), 0.7 * click + 0.3 * norm(plast))
    # pump back / forward
    add(out, ns(0.85), 0.45 * norm(scrape(rng, sr, 0.1, 1500, 0.8, 500)))
    add(out, ns(0.95), 0.85 * metal_click(rng, sr, (1300, 2500, 4200), 0.02, 0.12, 0.0005, 0.6))
    add(out, ns(1.05), 0.4 * norm(scrape(rng, sr, 0.08, 1600, 0.8, 500)))
    fwd = metal_click(rng, sr, (1200, 2300, 3900), 0.025, 0.15, 0.0005, 0.7)
    m = ns(0.1)
    thunk = np.sin(TAU * 180 * tv(m)) * env_ad(m, sr, 0.0005, 0.015)
    add(out, ns(1.14), mix(fwd, 0.45 * thunk))
    ir = make_ir(sr, 0.35, rng, pre=0.002, damp=0.6, er=4)
    return reverb(out, ir, 0.06)


@reg("sfx/shell_drop.wav")
def shell_drop(rng):
    sr = SR
    out = np.zeros(ns(1.2))
    t0, gap, a = 0.0, 0.15, 1.0
    for i in range(9):
        modes = [(rng.uniform(4000, 4500), rng.uniform(0.05, 0.09), rng.uniform(.4, 1)),
                 (rng.uniform(6800, 7400), rng.uniform(0.03, 0.06), rng.uniform(.3, 1)),
                 (rng.uniform(9300, 9900), rng.uniform(0.02, 0.04), rng.uniform(.2, .8)),
                 (rng.uniform(2500, 2800), rng.uniform(0.02, 0.05), rng.uniform(.1, .5))]
        hit = norm(strike(sr, modes, 0.2, 0.00015, rng, noise=0.3))
        m = ns(0.004)
        hit[:m] += 0.5 * hp(rng.standard_normal(m), 3000) * np.exp(-tv(m) / 0.0007)
        add(out, ns(t0), a * hit)
        t0 += gap
        gap *= rng.uniform(0.55, 0.7)
        a *= rng.uniform(0.55, 0.75)
        if gap < 0.012:
            break
    # short roll
    m = ns(0.25)
    roll = hp(crackle(rng, m, sr, 400, np.linspace(1, 0, m), 1.0), 3500)
    add(out, ns(t0), 0.15 * norm(roll))
    ir = make_ir(sr, 0.5, rng, pre=0.003, damp=0.5, er=4)
    return reverb(out, ir, 0.08)


@reg("sfx/weapon_break.wav")
def weapon_break(rng):
    sr = SR
    out = np.zeros(ns(1.6))
    m = ns(0.2)
    e = env_ad(m, sr, 0.001, 0.04)
    spl = bq(bp(crackle(rng, m, sr, 5000, e, 1.0), 2200, 0.6), "peak", 800, 1.2, sr, 6)
    add(out, 0, 0.8 * norm(spl))
    snap = lp(rng.standard_normal(ns(0.03)) * np.exp(-tv(ns(0.03)) / 0.003), 5000)
    add(out, 0, 0.9 * norm(snap))
    wood = strike(sr, [(rng.uniform(280, 340), 0.04, 1), (rng.uniform(700, 800), 0.03, .6), (1400, 0.02, .4)], 0.2, 0.002, rng)
    add(out, 0, 0.5 * norm(wood))
    head = metal_click(rng, sr, (1400, 2900, 4300), 0.18, 0.6, 0.0006, 0.3)
    add(out, ns(0.35), 0.6 * head)
    for i in range(4):
        piece = metal_click(rng, sr, (rng.uniform(1200, 1800), rng.uniform(2600, 3200), rng.uniform(4000, 5000)), 0.04, 0.15)
        add(out, ns(0.45 + i * rng.uniform(0.08, 0.14)), 0.25 * (0.7 ** i) * piece)
    ir = make_ir(sr, 0.5, rng, pre=0.003, damp=0.6, er=4)
    return reverb(out, ir, 0.09)


# =============================================================================
# WORLD
# =============================================================================

def creak(rng, sr, dur, rate_pts, res, jit=0.25):
    n = ns(dur, sr)
    rate = contour(n, sr, dur, rate_pts) * (1 + 0.35 * lfo_noise(rng, n, sr, 6, False))
    imp = pulse_train(rng, np.maximum(rate, 5), sr, amp_jit=0.35, rate_jit=jit)
    modes = [(f * rng.uniform(.97, 1.03), d, a) for f, d, a in res]
    ir = modal(sr, 0.12, modes, rng)
    y = fftconv(imp, ir)[:n]
    y += 0.08 * bp(rng.standard_normal(n), 2500, 0.7) * np.abs(np.sin(np.pi * np.arange(n) / n))
    return y * np.sin(np.pi * np.arange(n) / n) ** 0.5


HINGE = [(780, 0.02, 1.0), (1240, 0.015, 0.8), (1930, 0.01, 0.6), (2870, 0.008, 0.35), (420, 0.03, 0.4)]


@reg("sfx/door_open.wav")
def door_open(rng):
    sr = SR
    out = np.zeros(ns(1.7))
    latch = metal_click(rng, sr, (1900, 3300, 5200), 0.012, 0.08, 0.0003, 0.5)
    add(out, ns(0.01), 0.55 * latch)
    add(out, ns(0.06), 0.35 * metal_click(rng, sr, (2200, 3700, 5800), 0.008))
    cr = creak(rng, sr, 1.0, [(0, 25), (.2, 140), (.5, 70), (.7, 210), (1, 40)], HINGE)
    add(out, ns(0.12), 0.75 * norm(cr))
    w = whoosh(rng, sr, 0.8, [(0, 300), (.5, 700), (1, 300)], [(0, 0), (.5, 1), (1, 0)], 1.0)
    add(out, ns(0.15), 0.12 * norm(w))
    ir = make_ir(sr, 0.7, rng, pre=0.004, damp=0.6, er=6, er_span=0.03)
    return reverb(out, ir, 0.15)


@reg("sfx/door_close.wav")
def door_close(rng):
    sr = SR
    out = np.zeros(ns(1.5))
    w = whoosh(rng, sr, 0.25, [(0, 300), (1, 800)], [(0, 0), (.8, 1), (1, .5)], 1.0)
    add(out, 0, 0.2 * norm(w))
    add(out, ns(0.24), wood_impact(rng, sr, 0.008, scale=1.0, damp=0.8, rattle=3, low=1.2))
    add(out, ns(0.25), 0.55 * metal_click(rng, sr, (1700, 3000, 4800), 0.015, 0.1, 0.0003, 0.5))
    ir = make_ir(sr, 0.7, rng, pre=0.004, damp=0.6, er=6, er_span=0.03)
    return reverb(out, ir, 0.16)


@reg("sfx/door_locked.wav")
def door_locked(rng):
    sr = SR
    out = np.zeros(ns(1.4))
    times = [0.0, 0.13, 0.27, 0.55, 0.66]
    for i, t0 in enumerate(times):
        add(out, ns(t0), 0.4 * metal_click(rng, sr, (rng.uniform(1500, 1900), rng.uniform(2900, 3400), 5000), 0.012))
        add(out, ns(t0 + 0.03), 0.7 * metal_click(rng, sr, (rng.uniform(1100, 1400), rng.uniform(2300, 2700), 4100), 0.02, 0.1, 0.0004, 0.5))
        add(out, ns(t0 + 0.035), 0.35 * wood_impact(rng, sr, 0.004, scale=1.2, damp=0.4, rattle=0, low=0.3))
    ir = make_ir(sr, 0.6, rng, pre=0.004, damp=0.6, er=6, er_span=0.03)
    return reverb(out, ir, 0.14)


@reg("sfx/door_break.wav")
def door_break(rng):
    sr = SR
    out = np.zeros(ns(2.4))
    add(out, 0, 1.2 * wood_impact(rng, sr, 0.012, scale=0.9, damp=1.3, rattle=6, low=2.0))
    m = ns(0.45)
    e = env_ad(m, sr, 0.002, 0.09)
    spl = bq(bp(crackle(rng, m, sr, 6000, e, 1.0), 1800, 0.5), "peak", 600, 1.0, sr, 8)
    add(out, ns(0.005), 0.9 * norm(spl))
    for t0 in (0.0, 0.03, 0.11):
        s = lp(rng.standard_normal(ns(0.03)) * np.exp(-tv(ns(0.03)) / 0.004), 4000)
        add(out, ns(t0), rng.uniform(.5, .8) * norm(s))
    hinge = metal_click(rng, sr, (620, 1530, 2750), 0.25, 0.8, 0.001, 0.2)
    add(out, ns(0.09), 0.35 * hinge)
    for _ in range(9):
        t0 = rng.uniform(0.3, 1.4)
        pc = strike(sr, [(rng.uniform(300, 900), 0.03, 1), (rng.uniform(1100, 2200), 0.015, .5)], 0.12, 0.002, rng)
        add(out, ns(t0), rng.uniform(.08, .25) * norm(pc))
    ir = make_ir(sr, 0.8, rng, pre=0.005, damp=0.6, er=6, er_span=0.04)
    return reverb(out, ir, 0.18), dict(limit=1.5)


@reg("sfx/window_open.wav")
def window_open(rng):
    sr = SR
    out = np.zeros(ns(1.6))
    d = 0.85
    n = ns(d)
    vel = contour(n, sr, d, [(0, 0), (.1, .9), (.4, .6), (.6, 1), (.9, .7), (1, 0)])
    rough = np.clip(1 + 0.9 * lfo_noise(rng, n, sr, 40, False), 0, None)
    sc = bp(rng.standard_normal(n) * rough, 1100, 0.7) * vel + 0.4 * bp(crackle(rng, n, sr, 900), 2500, 0.8) * vel
    add(out, ns(0.05), 0.7 * norm(sc))
    imp = crackle(rng, n, sr, 40, vel, 1.0)
    glass = fftconv(imp, modal(sr, 0.2, [(2850, 0.06, 1), (4520, 0.05, .7), (6100, 0.04, .5)]))[:n]
    add(out, ns(0.05), 0.25 * norm(glass))
    add(out, ns(0.05 + d - 0.02), 0.6 * wood_impact(rng, sr, 0.005, scale=1.6, damp=0.35, rattle=2, low=0.3))
    ir = make_ir(sr, 0.6, rng, pre=0.004, damp=0.6, er=6, er_span=0.03)
    return reverb(out, ir, 0.12)


def glass_shards(rng, sr, n, count, t_burst=0.08, fall=(0.2, 1.2), amp=1.0):
    out = np.zeros(n)
    for i in range(count):
        if i < count * 0.55:
            t0 = rng.exponential(t_burst * 0.4)
            a = rng.uniform(0.3, 1.0)
        else:
            t0 = rng.uniform(*fall) + rng.exponential(0.05)
            a = rng.uniform(0.1, 0.5) * (1 - 0.6 * (t0 - fall[0]) / (fall[1] - fall[0] + 1e-9))
        f1 = loguni(rng, 2200, 8000)
        modes = [(f1, rng.uniform(0.02, 0.12), 1.0), (f1 * rng.uniform(1.5, 1.9), rng.uniform(0.01, 0.07), rng.uniform(.3, .8)),
                 (f1 * rng.uniform(2.3, 3.1), rng.uniform(0.008, 0.04), rng.uniform(.2, .6))]
        s = strike(sr, modes, 0.3, 0.0001, rng)
        add(out, ns(t0, sr), amp * a * norm(s))
    return out


@reg("sfx/glass_break.wav")
def glass_break(rng):
    sr = SR
    n = ns(2.0)
    out = np.zeros(n)
    m = ns(0.05)
    crack = hp(rng.standard_normal(m) * np.exp(-tv(m) / 0.004), 1200)
    add(out, 0, 0.9 * norm(crack))
    thump = np.sin(TAU * 140 * tv(m)) * env_ad(m, sr, 0.001, 0.012)
    add(out, 0, 0.4 * thump)
    out += 0.9 * glass_shards(rng, sr, n, 110)
    m = ns(0.4)
    wash = hp(rng.standard_normal(m), 2500) * env_ad(m, sr, 0.001, 0.07)
    add(out, 0, 0.35 * norm(wash))
    ir = make_ir(sr, 0.7, rng, pre=0.004, damp=0.5, er=6)
    return reverb(out, ir, 0.12), dict(limit=1.3)


def hammer(v):
    def fn(rng):
        sr = SR
        out = np.zeros(ns(1.0))
        steel = metal_click(rng, sr, (rng.uniform(3000, 3300), rng.uniform(5200, 5600), rng.uniform(7700, 8100), 9800),
                            [0.02, 0.012][v], 0.2, 0.0001, 0.6)
        nail = modal(sr, 0.4, [(rng.uniform(1800, 2000), [0.09, 0.03][v], 1), (rng.uniform(4400, 4800), [0.05, 0.02][v], .6)], rng)
        add(out, 0, mix([0.7, 0.45][v] * steel, [0.25, 0.1][v] * norm(nail)))
        plank = strike(sr, [(rng.uniform(170, 200), 0.07, 1), (rng.uniform(300, 340), 0.05, .7),
                            (rng.uniform(500, 560), 0.04, .5), (rng.uniform(870, 950), 0.025, .35)], 0.5, 0.0015, rng, 0.3)
        add(out, ns(0.001), [0.7, 1.0][v] * norm(plank))
        ir = make_ir(sr, 0.6, rng, pre=0.004, damp=0.6, er=5, er_span=0.03)
        return reverb(out, ir, 0.12)
    return fn


for _v in range(2):
    reg_fn(f"sfx/barricade_hammer_{_v + 1}.wav", hammer(_v))


@reg("sfx/saw_wood.wav")
def saw_wood(rng):
    sr = SR
    strokes = [(0.0, 0.42, 1.0), (0.46, 0.38, 0.7), (0.88, 0.42, 1.0), (1.34, 0.38, 0.7), (1.76, 0.44, 1.0)]
    out = np.zeros(ns(2.6))
    blade = [(rng.uniform(1150, 1250), 0.015, 1), (rng.uniform(2250, 2400), 0.01, .7), (rng.uniform(3700, 3900), 0.008, .5),
             (rng.uniform(520, 600), 0.02, .5)]
    bir = modal(sr, 0.06, blade, rng)
    for t0, d, g in strokes:
        n = ns(d)
        vel = np.sin(np.pi * np.arange(n) / n) ** 1.2
        imp = pulse_train(rng, 40 + 230 * vel * g, sr, amp_jit=0.45, rate_jit=0.1)
        teeth = fftconv(imp * vel, bir)[:n]
        fr = bp(rng.standard_normal(n), 3200, 0.6) * vel
        dust = hp(crackle(rng, n, sr, 600, vel), 2500)
        add(out, ns(t0), g * (norm(teeth) + 0.4 * norm(fr) + 0.2 * norm(dust)))
    ir = make_ir(sr, 0.5, rng, pre=0.004, damp=0.6, er=5)
    return reverb(out, ir, 0.1)


@reg("sfx/dig_1.wav")
def dig_1(rng):
    sr = SR
    out = np.zeros(ns(1.6))
    d = 0.28
    n = ns(d)
    e = env_pts(n, sr, [(0, 0), (.03, 1), (d * .7, .7), (d, 0)])
    grit = lp(crackle(rng, n, sr, 4000, e, 1.0), 2800) + 0.3 * lp(rng.standard_normal(n) * e, 1200)
    add(out, 0, 0.8 * norm(grit))
    blade = modal(sr, 0.15, [(1100, 0.04, 1), (2700, 0.03, .6), (4100, 0.02, .4)], rng)
    add(out, 0, 0.12 * norm(blade))
    m = ns(0.2)
    th = np.sin(TAU * np.cumsum(80 + 40 * np.exp(-tv(m) / 0.02)) / sr) * env_ad(m, sr, 0.003, 0.04)
    add(out, ns(0.02), 0.5 * th)
    d2 = 0.5
    n2 = ns(d2)
    e2 = env_pts(n2, sr, [(0, 0), (.05, 1), (.2, .6), (d2, 0)])
    toss = lp(crackle(rng, n2, sr, 2500, e2, 1.5), 1800) + 0.15 * lp(rng.standard_normal(n2) * e2, 800)
    add(out, ns(0.65), 0.55 * norm(toss))
    ir = make_ir(sr, 0.35, rng, pre=0.004, damp=0.8, er=3)
    return reverb(out, ir, 0.05)


def rustle(rng, sr, dur, fc=2500, q=0.6, crinkle=800):
    n = ns(dur, sr)
    e = np.sin(np.pi * np.arange(n) / n) ** 1.5 * np.clip(1 + 0.6 * lfo_noise(rng, n, sr, 25, False), 0, None)
    x = bp(rng.standard_normal(n), fc, q) * e
    c = hp(crackle(rng, n, sr, crinkle, e, 1.5), 2500)
    return norm(x) + 0.4 * norm(c)


@reg("sfx/pickup_1.wav")
def pickup_1(rng):
    sr = SR
    out = np.zeros(ns(0.5))
    add(out, 0, 0.8 * rustle(rng, sr, 0.22, 2200))
    m = ns(0.15)
    thud = lp(rng.standard_normal(m), 400) * env_ad(m, sr, 0.003, 0.025)
    add(out, ns(0.12), 0.5 * norm(thud))
    return out


@reg("sfx/pickup_2.wav")
def pickup_2(rng):
    sr = SR
    out = np.zeros(ns(0.6))
    add(out, 0, 0.5 * rustle(rng, sr, 0.18, 2600))
    add(out, ns(0.09), 0.7 * metal_click(rng, sr, (2700, 4400, 6300), 0.05, 0.25, 0.0004, 0.3))
    add(out, ns(0.13), 0.35 * metal_click(rng, sr, (3100, 5000, 7000), 0.03, 0.2, 0.0004, 0.3))
    return out


@reg("sfx/drop_1.wav")
def drop_1(rng):
    sr = SR
    out = np.zeros(ns(0.8))
    hit = strike(sr, [(rng.uniform(140, 170), 0.04, 1), (rng.uniform(380, 450), 0.03, .7), (rng.uniform(900, 1100), 0.02, .4),
                      (rng.uniform(2000, 2400), 0.01, .25)], 0.3, 0.002, rng, 0.3)
    add(out, 0, norm(hit))
    add(out, ns(0.13), 0.35 * norm(hit[:ns(0.15)]))
    add(out, ns(0.2), 0.12 * norm(hit[:ns(0.1)]))
    add(out, 0, 0.3 * rustle(rng, sr, 0.1, 1800))
    ir = make_ir(sr, 0.5, rng, pre=0.004, damp=0.6, er=5)
    return reverb(out, ir, 0.1)


def mouth_crunch(rng, sr, dur, rate=3000):
    n = ns(dur, sr)
    e = env_ad(n, sr, 0.003, dur / 3)
    c = crackle(rng, n, sr, rate, e, 1.0)
    return bq(lp(c, 3500, sr), "peak", 1100, 1.0, sr, 6)


def chew(rng, sr, dur):
    n = ns(dur, sr)
    e = np.sin(np.pi * np.arange(n) / n) ** 2
    x = lp(rng.standard_normal(n), 450) * e
    w = bp(crackle(rng, n, sr, 300, e, 1.0), 1500, 1.0)
    return norm(x) + 0.35 * norm(w)


def gulp(rng, sr):
    m = ns(0.16, sr)
    t = tv(m, sr)
    f = 140 + 260 * np.exp(-t / 0.03)
    g = np.sin(TAU * np.cumsum(f) / sr) * env_ad(m, sr, 0.004, 0.035)
    g = bq(g, "peak", 900, 2.0, sr, 6)
    k = lp(rng.standard_normal(m) * np.exp(-t / 0.005), 2500)
    return norm(g) + 0.3 * norm(k)


def exhale(rng, sr, dur, fc=1100):
    """Breathy exhale: aspiration noise through vocal-tract formants (fc sets the vowel colour)."""
    n = ns(dur, sr)
    e = env_pts(n, sr, [(0, 0), (dur * .15, 1), (dur, 0)])
    vow = "h" if fc >= 1100 else "uh"
    return voice(rng, n, sr, 110.0, e, [(0, "h"), (dur, vow)], fscale=fc / 1100, bw=1.8, noise=1.0, voiced=0.0,
                 hpf=250, lpf=5000)


@reg("sfx/eat_1.wav")
def eat_1(rng):
    sr = SR
    out = np.zeros(ns(1.7))
    add(out, 0, norm(mouth_crunch(rng, sr, 0.18, 3500)))
    for i, t0 in enumerate((0.35, 0.65, 0.95, 1.22)):
        add(out, ns(t0), 0.45 * chew(rng, sr, 0.2))
        add(out, ns(t0 + 0.02), 0.4 * norm(mouth_crunch(rng, sr, 0.1, 1500 - 300 * i)))
    out = sfilt(out, sr, lambda f: m_lp(f, 5000))
    return out


@reg("sfx/eat_2.wav")
def eat_2(rng):
    sr = SR
    out = np.zeros(ns(1.8))
    for t0 in (0.0, 0.3, 0.55, 0.85, 1.1):
        add(out, ns(t0), rng.uniform(.5, .8) * norm(squelch(rng, sr, rng.uniform(0.08, 0.14), 1600, 350)))
        add(out, ns(t0 + 0.05), 0.35 * chew(rng, sr, 0.18))
    add(out, ns(1.35), 0.8 * gulp(rng, sr))
    out += 0.12 * norm(bubbles(rng, len(out), sr, 12, 400, 1400, t1=1.2, tau=(0.003, 0.008)))
    return sfilt(out, sr, lambda f: m_lp(f, 5000))


@reg("sfx/drink_1.wav")
def drink_1(rng):
    sr = SR
    out = np.zeros(ns(1.9))
    for t0 in (0.05, 0.42, 0.78):
        add(out, ns(t0), gulp(rng, sr))
        add(out, ns(t0 + 0.04), 0.15 * norm(bubbles(rng, ns(0.2), sr, 40, 500, 1500, tau=(0.003, 0.008))))
    add(out, ns(1.15), 0.45 * norm(exhale(rng, sr, 0.55, 1200)))
    return out


@reg("sfx/drink_2.wav")
def drink_2(rng):
    sr = SR
    out = np.zeros(ns(2.0))
    n = ns(1.0)
    slosh = bp(rng.standard_normal(n), 700, 1.0) * np.clip(lfo_noise(rng, n, sr, 6, False), 0, None) * np.sin(np.pi * np.arange(n) / n)
    add(out, 0, 0.3 * norm(slosh))
    glug = np.zeros(n)
    for i, t0 in enumerate(np.arange(0.1, 0.95, 0.12)):
        add(glug, ns(t0 + rng.uniform(-.01, .01)), bubble(sr, rng.uniform(260, 420), rng.uniform(0.02, 0.035), 1.5))
    add(out, 0, 0.6 * norm(glug))
    for t0 in (0.25, 0.6, 0.95):
        add(out, ns(t0), 0.7 * gulp(rng, sr))
    add(out, ns(1.25), 0.3 * norm(exhale(rng, sr, 0.5, 1100)))
    return out


@reg("sfx/bandage_1.wav")
def bandage_1(rng):
    sr = SR
    out = np.zeros(ns(1.4))
    d = 0.38
    n = ns(d)
    e = env_pts(n, sr, [(0, 0), (.02, 1), (d * .6, .8), (d, 0)]) * np.clip(1 + 0.5 * lfo_noise(rng, n, sr, 30, False), 0, None)
    tear = bp(crackle(rng, n, sr, 5000, e, 0.8), 2600, 0.5) + 0.2 * bp(rng.standard_normal(n) * e, 3000, 0.8)
    add(out, 0, norm(tear))
    for t0 in (0.5, 0.85):
        add(out, ns(t0), 0.4 * rustle(rng, sr, 0.3, 1800, 0.7, 300))
    return out


@reg("sfx/zipper_1.wav")
def zipper_1(rng):
    sr = SR
    d = 0.6
    n = ns(d)
    rate = contour(n, sr, d, [(0, 80), (.25, 420), (.7, 380), (1, 90)])
    imp = pulse_train(rng, rate, sr, amp_jit=0.35, rate_jit=0.08)
    ker = modal(sr, 0.01, [(3600, 0.0015, 1), (6200, 0.001, .7), (2100, 0.002, .5)])
    teeth = fftconv(imp, ker)[:n]
    sl = hp(rng.standard_normal(n), 4000) * contour(n, sr, d, [(0, 0), (.2, 1), (.8, 1), (1, 0)])
    out = norm(teeth) + 0.12 * norm(sl)
    return pad_tail(out, 0.1)


@reg("sfx/book_page_1.wav")
def book_page_1(rng):
    sr = SR
    out = np.zeros(ns(0.8))
    add(out, 0, 0.6 * rustle(rng, sr, 0.25, 3000, 0.7, 1500))
    w = whoosh(rng, sr, 0.3, [(0, 800), (.6, 2800), (1, 1500)], [(0, 0), (.6, 1), (1, 0)], 0.8)
    add(out, ns(0.15), 0.5 * norm(w))
    m = ns(0.08)
    flap = lp(rng.standard_normal(m), 900) * env_ad(m, sr, 0.002, 0.015)
    add(out, ns(0.42), 0.35 * norm(flap))
    return out


@reg("sfx/fishing_cast.wav")
def fishing_cast(rng):
    sr = SR
    out = np.zeros(ns(1.8))
    w = whoosh(rng, sr, 0.28, [(0, 1200), (.5, 3800), (1, 1000)], [(0, 0), (.5, 1), (1, 0)], 0.3, tonal=1.5)
    add(out, 0, 0.8 * norm(w))
    d = 1.2
    n = ns(d)
    rate = contour(n, sr, d, [(0, 320), (.3, 220), (1, 25)])
    imp = pulse_train(rng, rate, sr, amp_jit=0.2)
    ker = modal(sr, 0.02, [(2900, 0.003, 1), (5100, 0.002, .6)])
    ratchet = fftconv(imp * contour(n, sr, d, [(0, 1), (1, .2)]), ker)[:n]
    line = hp(rng.standard_normal(n), 5000) * contour(n, sr, d, [(0, 1), (.4, .3), (1, 0)])
    add(out, ns(0.18), 0.55 * norm(ratchet) + 0.08 * norm(line))
    return out


@reg("sfx/fishing_splash.wav")
def fishing_splash(rng):
    sr = SR
    out = np.zeros(ns(1.2))
    m = ns(0.03)
    add(out, 0, 0.5 * norm(lp(rng.standard_normal(m) * np.exp(-tv(m) / 0.005), 1500)))
    add(out, ns(0.004), 0.9 * norm(bubble(sr, rng.uniform(380, 450), 0.035, 1.6)))
    m = ns(0.25)
    spray = bp(rng.standard_normal(m), 2500, 0.6) * env_ad(m, sr, 0.003, 0.05)
    add(out, ns(0.005), 0.5 * norm(spray))
    out += 0.45 * norm(bubbles(rng, len(out), sr, 30, 900, 3000, t0=0.08, t1=0.55, tau=(0.003, 0.01)))
    ir = make_ir(sr, 0.6, rng, pre=0.01, damp=0.7, er=3)
    return reverb(out, ir, 0.1)


@reg("sfx/fire_ignite.wav")
def fire_ignite(rng):
    sr = SR
    out = np.zeros(ns(2.0))
    m = ns(0.09)
    scr = bp(crackle(rng, m, sr, 4000, env_ad(m, sr, 0.003, 0.03), 1.0) + 0.3 * rng.standard_normal(m) * env_ad(m, sr, 0.003, 0.03), 3500, 0.6)
    add(out, 0, 0.6 * norm(scr))
    d = 1.2
    n = ns(d)
    x = colored(rng, n, sr, -3)

    def mask(f, t):
        fc = 250 + 2200 * np.clip(t / 0.25, 0, 1) * np.exp(-np.maximum(t - 0.25, 0) / 0.5)
        return m_lp(f, fc + 200, 2) * m_hp(f, 80)
    fl = stft_filter(x, sr, mask, nfft=512, hop=64) * contour(n, sr, d, [(0, 0), (.2, 1), (.5, .55), (1, 0)])
    add(out, ns(0.06), norm(fl))
    cr = hp(crackle(rng, n, sr, 30, contour(n, sr, d, [(0, 0), (.25, 1), (1, .6)]), 1.0), 1500)
    add(out, ns(0.06), 0.35 * norm(cr))
    return out


@reg("sfx/car_door.wav")
def car_door(rng):
    sr = SR
    out = np.zeros(ns(1.0))
    modes = [(85, 0.09, 1), (142, 0.07, .8), (213, 0.06, .7), (330, 0.05, .6), (520, 0.035, .5), (780, 0.025, .35),
             (1240, 0.02, .25), (1900, 0.015, .2)]
    body = strike(sr, [(f * rng.uniform(.96, 1.04), d, a) for f, d, a in modes], 0.6, 0.006, rng, 0.2)
    add(out, 0, norm(body))
    m = ns(0.1)
    seal = lp(rng.standard_normal(m), 400) * env_ad(m, sr, 0.002, 0.02)
    add(out, 0, 0.6 * norm(seal))
    add(out, ns(0.004), 0.5 * metal_click(rng, sr, (1900, 3300, 5100), 0.02, 0.1, 0.0004, 0.5))
    add(out, ns(0.028), 0.35 * metal_click(rng, sr, (2100, 3600, 5600), 0.015, 0.1, 0.0004, 0.5))
    ir = make_ir(sr, 0.4, rng, pre=0.004, damp=0.7, er=4)
    return reverb(out, ir, 0.07)


def engine_pulses(rng, sr, n, times, gains, lpf=1500, modes=None):
    """Engine firing: each pulse is a short noise puff through exhaust / block resonances."""
    modes = modes or [(92, 0.02, 1.0), (175, 0.015, .6), (350, 0.01, .35), (690, 0.006, .25), (1300, 0.004, .15)]
    kernels = []
    for c in range(4):
        m = ns(0.08, sr)
        exc = lp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.003), lpf, sr)
        ir = modal(sr, 0.08, [(f * rng.uniform(.95, 1.05), d, a) for f, d, a in modes], rng)
        kernels.append(norm(fftconv(exc, ir)[:m]))
    pos = (np.asarray(times) * sr).astype(np.int64)
    k = np.arange(len(pos)) % 4
    return scatter(n, kernels, pos, np.asarray(gains), k, wrap=False)


def crank(rng, sr, dur, rate_pts, motor_pts):
    n = ns(dur, sr)
    rate = contour(n, sr, dur, rate_pts)
    ph = np.cumsum(rate / sr)
    comp = 0.5 + 0.5 * np.cos(TAU * ph)  # compression cycles
    f = contour(n, sr, dur, motor_pts) * (1 - 0.18 * comp)
    pm = TAU * np.cumsum(f) / sr
    motor = harmonics(pm, f, sr, 1.0, kmax=30)
    motor = bq(motor, "peak", 1200, 1.0, sr, 6)
    amp = 0.6 + 0.4 * comp
    chug = lp(rng.standard_normal(n), 300) * comp ** 3
    gear = hp(rng.standard_normal(n), 2500) * 0.15
    return (norm(motor) + 0.6 * norm(chug) + 0.1 * norm(gear)) * amp


@reg("sfx/car_start.wav")
def car_start(rng):
    sr = SR
    dur = 3.6
    n = ns(dur)
    out = np.zeros(n)
    add(out, 0, 0.4 * metal_click(rng, sr, (1500, 2600, 3900), 0.01))
    cr = crank(rng, sr, 1.1, [(0, 4.0), (1, 5.0)], [(0, 170), (.2, 220), (1, 240)])
    add(out, ns(0.05), 0.7 * cr * contour(len(cr), sr, 1.1, [(0, 1), (.85, 1), (1, .2)]))
    # catch: firing rate ramps up then settles at idle
    t = np.arange(ns(dur - 1.0)) / sr
    rate = np.interp(t, [0, .15, .5, .9, 1.4, 2.6], [8, 20, 52, 45, 29, 28.4])
    ph = np.cumsum(rate / sr)
    idx = np.nonzero(np.diff(np.floor(ph)) > 0)[0] + 1
    times = idx / sr + 1.0
    gains = np.interp(idx / sr, [0, .5, 1.0, 2.6], [.8, 1.0, .75, .6]) * (1 + 0.08 * rng.standard_normal(len(idx)))
    eng = engine_pulses(rng, sr, n, times, gains)
    whine = np.zeros(n)
    rate_full = np.concatenate([np.zeros(ns(1.0)), rate])[:n]
    pw = TAU * np.cumsum(rate_full * 40) / sr
    whine = np.sin(pw) * (rate_full > 0) * 0.006
    out += 0.9 * norm(eng) + whine
    out = sat(norm(out), 1.8, 0.05)
    ir = make_ir(sr, 0.5, rng, pre=0.005, damp=0.7, er=4)
    return reverb(out, ir, 0.06)


@reg("sfx/car_start_fail.wav")
def car_start_fail(rng):
    sr = SR
    out = np.zeros(ns(2.7))
    add(out, 0, 0.4 * metal_click(rng, sr, (1500, 2600, 3900), 0.01))
    cr = crank(rng, sr, 1.9, [(0, 4.2), (.6, 3.6), (1, 2.4)], [(0, 200), (.5, 180), (1, 120)])
    add(out, ns(0.05), 0.75 * cr * contour(len(cr), sr, 1.9, [(0, 1), (.8, .9), (1, 0)]))
    sput = engine_pulses(rng, sr, len(out), [0.62, 0.95, 1.33], [0.5, 0.35, 0.25])
    out += 0.6 * norm(sput)
    add(out, ns(2.15), 0.35 * metal_click(rng, sr, (1300, 2400, 3700), 0.012))
    ir = make_ir(sr, 0.5, rng, pre=0.005, damp=0.7, er=4)
    return reverb(out, ir, 0.06)


@reg("sfx/car_crash.wav")
def car_crash(rng):
    sr = SR
    n = ns(3.2)
    out = np.zeros(n)
    m = ns(1.0)
    t = tv(m)
    boom = np.sin(TAU * np.cumsum(42 + 60 * np.exp(-t / 0.03)) / sr) * env_ad(m, sr, 0.002, 0.25)
    add(out, 0, 1.0 * norm(boom))
    add(out, 0, 0.6 * norm(lp(rng.standard_normal(m), 400) * env_ad(m, sr, 0.002, 0.12)))
    modes = [(loguni(rng, 250, 6000), rng.uniform(0.05, 0.4), rng.uniform(0.3, 1.0)) for _ in range(40)]
    ir = modal(sr, 1.2, modes, rng)
    exc = crackle(rng, ns(0.35), sr, 600, env_ad(ns(0.35), sr, 0.001, 0.08), 0.8)
    exc[0] = 1.0
    metal = fftconv(exc, ir)[:ns(1.5)]
    add(out, 0, 0.9 * norm(metal))
    m = ns(0.6)
    crunch = lp(crackle(rng, m, sr, 4000, env_ad(m, sr, 0.002, 0.15), 1.0), 3500)
    add(out, ns(0.01), 0.6 * norm(crunch))
    out += 0.45 * glass_shards(rng, sr, n, 60, 0.1, (0.3, 1.3), 1.0)
    for _ in range(6):
        pc = metal_click(rng, sr, (loguni(rng, 600, 1500), loguni(rng, 1800, 3500), loguni(rng, 4000, 6500)), 0.06, 0.3, 0.001, 0.3)
        add(out, ns(rng.uniform(0.4, 2.0)), rng.uniform(0.08, 0.2) * pc)
    irr = make_ir(sr, 1.4, rng, pre=0.01, damp=0.7, er=6, er_span=0.08)
    return reverb(out, irr, 0.22), dict(limit=1.8)


@reg("sfx/car_horn.wav")
def car_horn(rng):
    sr = SR
    d = 0.85
    n = ns(d)
    t = tv(n)
    out = np.zeros(n)
    for f in (412.0, 518.0):
        fr = f * (1 - 0.02 * np.exp(-t / 0.03)) * (1 + 0.002 * lfo_noise(rng, n, sr, 8, False))
        ph = TAU * np.cumsum(fr) / sr
        out += harmonics(ph, fr, sr, 0.9, kmax=24)
    out = sfilt(out, sr, lambda f: m_peak(f, 850, 1.2, 8) * m_peak(f, 1700, 1.5, 6) * m_peak(f, 2600, 2, 4) * m_lp(f, 4500, 2) * m_hp(f, 300, 2))
    out = sat(norm(out), 2.0, 0.1)
    out *= env_pts(n, sr, [(0, 0), (0.015, 1), (d - 0.04, 1), (d, 0)])
    ir = make_ir(sr, 0.9, rng, pre=0.02, damp=0.7, er=4)
    return reverb(pad_tail(out, 0.5), ir, 0.15)


# =============================================================================
# PLAYER
# =============================================================================

HURT = [
    dict(dur=0.42, f0=[(0, 150), (.15, 185), (.6, 160), (1, 120)], track=[(0, "uh"), (.6, "uh"), (1, "u")], noise=.18, rough=.2),
    dict(dur=0.5, f0=[(0, 165), (.12, 205), (.5, 175), (1, 125)], track=[(0, "a"), (.5, "ae"), (1, "uh")], noise=.25, rough=.35),
    dict(dur=0.6, f0=[(0, 120), (.3, 135), (.45, 190), (.75, 165), (1, 120)], track=[(0, "n"), (.35, "n"), (.5, "a"), (1, "uh")], noise=.2, rough=.25),
]


def player_hurt(i):
    def fn(rng):
        p = HURT[i]
        sr = SR
        d = p["dur"]
        n = ns(d)
        t = tv(n) / d
        f0 = contour(n, sr, d, p["f0"]) * (1 + 0.02 * lfo_noise(rng, n, sr, 6, False))
        amp = np.interp(t, [0, .04, .5, .85, 1], [0, 1, .85, .3, 0])
        if i == 2:
            amp = np.interp(t, [0, .05, .35, .45, .6, .85, 1], [0, .45, .5, 1, .9, .3, 0])
        y = voice(rng, n, sr, f0, amp, track_s(p["track"], d), fscale=1.0, bw=1.1, tilt=1.35, jitter=.015,
                  shimmer=.07, rough=p["rough"], rough_rate=30, noise=p["noise"], fry=np.interp(t, [0, .7, 1], [0, .1, .6]))
        y = sat(norm(y), 1.6, 0.1)
        out = np.zeros(n + ns(0.5))
        add(out, 0, y)
        add(out, ns(d * 0.8), 0.12 * norm(exhale(rng, sr, 0.3, 1300)))
        ir = make_ir(sr, 0.4, rng, pre=0.003, damp=0.6, er=4)
        return reverb(out, ir, 0.05)
    return fn


for _i in range(3):
    reg_fn(f"sfx/player_hurt_{_i + 1}.wav", player_hurt(_i))


@reg("sfx/player_death.wav")
def player_death(rng):
    sr = SR
    d = 1.7
    n = ns(d)
    t = tv(n) / d
    f0 = np.interp(t, [0, .08, .3, .7, 1], [170, 210, 165, 110, 80]) * (1 + 0.03 * lfo_noise(rng, n, sr, 5, False))
    amp = np.interp(t, [0, .04, .3, .7, 1], [0, 1, .8, .4, 0])
    y = voice(rng, n, sr, f0, amp, [(0, "a"), (.6, "aw"), (1.2, "o"), (d, "u")], fscale=1.0, bw=1.2, tilt=1.3,
              jitter=.025, shimmer=.1, rough=.4, rough_rate=25, noise=.2 + .3 * t, fry=np.interp(t, [0, .5, 1], [.05, .3, .9]))
    y = sat(norm(y), 1.8, 0.1)
    out = np.zeros(n + ns(1.8))
    add(out, 0, y)
    add(out, ns(d * 0.85), 0.25 * norm(exhale(rng, sr, 0.9, 900)))
    add(out, ns(1.45), 0.8 * norm(body_fall(rng, sr)))
    ir = make_ir(sr, 0.5, rng, pre=0.004, damp=0.6, er=4)
    return reverb(out, ir, 0.07)


# =============================================================================
# UI  (soft, tasteful)
# =============================================================================

def soft_tone(sr, f, dur, decay, bright=0.4, fm=1.0):
    n = ns(dur, sr)
    t = tv(n, sr)
    I = bright * 2.0 * np.exp(-t / (decay * 0.3))
    y = np.sin(TAU * f * t + I * np.sin(TAU * f * fm * t))
    return fades(y * env_ad(n, sr, 0.004, decay), sr, 0.0, dur * 0.4)


@reg("sfx/ui_click.wav")
def ui_click(rng):
    sr = SR
    out = np.zeros(ns(0.12))
    s = strike(sr, [(1650, 0.008, 1), (2950, 0.005, .5), (240, 0.012, .6)], 0.1, 0.0008, rng)
    add(out, 0, norm(s))
    return sfilt(out, sr, lambda f: m_lp(f, 5000))


@reg("sfx/ui_hover.wav")
def ui_hover(rng):
    sr = SR
    out = np.zeros(ns(0.09))
    s = strike(sr, [(2300, 0.006, 1), (3700, 0.004, .4)], 0.08, 0.0012, rng)
    add(out, 0, norm(s))
    return sfilt(out, sr, lambda f: m_lp(f, 4500))


@reg("sfx/ui_confirm.wav")
def ui_confirm(rng):
    sr = SR
    out = np.zeros(ns(0.9))
    add(out, 0, 0.8 * soft_tone(sr, 523.25, 0.6, 0.18, 0.5))
    add(out, ns(0.075), soft_tone(sr, 783.99, 0.7, 0.25, 0.5))
    out = sfilt(out, sr, lambda f: m_lp(f, 4000))
    ir = make_ir(sr, 0.8, rng, pre=0.01, damp=0.5, er=3)
    return reverb(out, ir, 0.15)


@reg("sfx/ui_back.wav")
def ui_back(rng):
    sr = SR
    out = np.zeros(ns(0.7))
    add(out, 0, 0.9 * soft_tone(sr, 587.33, 0.5, 0.12, 0.4))
    add(out, ns(0.07), 0.8 * soft_tone(sr, 440.0, 0.5, 0.15, 0.4))
    out = sfilt(out, sr, lambda f: m_lp(f, 3500))
    ir = make_ir(sr, 0.6, rng, pre=0.01, damp=0.5, er=3)
    return reverb(out, ir, 0.12)


@reg("sfx/ui_error.wav")
def ui_error(rng):
    sr = SR
    out = np.zeros(ns(0.5))
    for t0 in (0.0, 0.13):
        m = ns(0.1)
        t = tv(m)
        ph = TAU * 146.8 * t
        y = harmonics(ph, np.full(m, 146.8), sr, 1.2, kmax=20) * env_pts(m, sr, [(0, 0), (.01, 1), (.07, .8), (.1, 0)])
        add(out, ns(t0), y)
    return sfilt(out, sr, lambda f: m_lp(f, 1200, 2) * m_hp(f, 100))


@reg("sfx/notify.wav")
def notify(rng):
    sr = SR
    out = np.zeros(ns(1.6))
    add(out, 0, 0.7 * soft_tone(sr, 659.25, 1.2, 0.5, 0.35, 2.0))
    add(out, ns(0.11), 0.6 * soft_tone(sr, 987.77, 1.2, 0.6, 0.3, 2.0))
    out = sfilt(out, sr, lambda f: m_lp(f, 4500))
    ir = make_ir(sr, 1.2, rng, pre=0.01, damp=0.5, er=4)
    return reverb(out, ir, 0.2)


# =============================================================================
# EVENT ONE-SHOTS (thunder, distant stuff)
# =============================================================================

def thunder(v):
    def fn(rng):
        sr = SR
        dur = [8.0, 7.0, 6.5][v]
        n = ns(dur)
        t = tv(n)
        br = colored(rng, n, sr, -6)
        env = np.zeros(n)
        onset = [0.08, 0.35, 0.7][v]
        tc = onset
        for i in range([8, 6, 5][v]):
            w = rng.uniform(0.25, 1.1) * (1 + 0.3 * i)
            a = rng.uniform(0.5, 1.0) * math.exp(-(tc - onset) / 2.8)
            if i == 0:
                a = 1.0
            tt = np.maximum(t - tc, 0)
            env += a * (tt / (w * 0.3)) ** 1.5 * np.exp(-tt / (w * 0.6)) * (t > tc)
            tc += rng.exponential(0.55) + 0.15
        env /= env.max()
        env = fades(env, sr, 0.0, 2.0)
        fc = [480, 300, 190][v]
        rumble = lp(br, fc, sr, 4) * env * np.clip(1 + 0.35 * lfo_noise(rng, n, sr, 6, False), 0.1, None)
        out = norm(rumble)
        if v == 0:
            m = ns(0.6)
            ce = env_ad(m, sr, 0.001, 0.12)
            cr = bp(crackle(rng, m, sr, 5000, ce, 1.0), 2200, 0.5)
            add(out, ns(0.03), 0.8 * norm(cr))
            m = ns(1.4)
            tear = bp(rng.standard_normal(m), 700, 0.6) * env_ad(m, sr, 0.01, 0.4) * np.clip(lfo_noise(rng, m, sr, 25, False), 0, None)
            add(out, ns(0.05), 0.5 * norm(tear))
            for _ in range(3):
                add(out, ns(rng.uniform(0.02, 0.15)), rng.uniform(.4, .8) * norm(lp(rng.standard_normal(ns(0.02)) * np.exp(-tv(ns(0.02)) / 0.003), 6000)))
        elif v == 1:
            m = ns(1.0)
            tear = bp(rng.standard_normal(m), 500, 0.7) * env_ad(m, sr, 0.03, 0.3)
            add(out, ns(onset), 0.25 * norm(tear))
        ir = make_ir(sr, 3.0, rng, pre=0.05, damp=0.8, er=0, attack=0.1)
        out = reverb(pad_tail(out, 3.5), ir, 0.45)
        return out, dict(limit=1.5)
    return fn


for _v in range(3):
    reg_fn(f"sfx/thunder_{_v + 1}.wav", thunder(_v))


def distant_gunshots(v):
    def fn(rng):
        sr = SR
        n = ns(5.0)
        dry = np.zeros(n)
        shots = [[0.1, 0.95, 1.2, 2.7], [0.1 + i * 0.095 for i in range(7)] + [2.1]][v]
        for t0 in shots:
            p = dict(GUNS["rifle" if v == 1 else "pistol"])
            s = gun_dry(rng, sr, p, 0.4)
            s = lp(s, 1100, sr, 4)
            add(dry, ns(t0 + rng.uniform(-.01, .01)), rng.uniform(0.6, 1.0) * norm(s))
        ir = urban_tail_ir(rng, sr, 2.4, [(0.18, 0.5), (0.4, 0.4), (0.7, 0.3), (1.05, 0.2)])
        wet = fftconv(dry, ir)[:n]
        out = 0.5 * norm(dry) + 0.9 * norm(wet)
        return lp(out, 1600, sr)
    return fn


for _v in range(2):
    reg_fn(f"sfx/distant_gunshots_{_v + 1}.wav", distant_gunshots(_v))


@reg("sfx/distant_scream_1.wav")
def distant_scream_1(rng):
    sr = SR
    d = 1.7
    n = ns(d)
    t = tv(n) / d
    vib = 1 + 0.025 * np.sin(TAU * 5.8 * tv(n)) * np.interp(t, [0, .3, 1], [0, 1, 1])
    f0 = np.interp(t, [0, .08, .4, .8, 1], [380, 560, 600, 520, 380]) * vib * (1 + 0.02 * lfo_noise(rng, n, sr, 8, False))
    amp = np.interp(t, [0, .05, .6, .85, 1], [0, 1, .9, .5, 0])
    y = voice(rng, n, sr, f0, amp, [(0, "a"), (.6, "ae"), (1.3, "a"), (d, "aw")], fscale=1.15, bw=1.2, tilt=1.0,
              jitter=.02, shimmer=.1, rough=.45, rough_rate=50, noise=.25, lpf=6000)
    y = sat(norm(y), 3.0, 0.1)
    y = lp(pad_tail(y, 3.0), 2200, sr)
    ir = urban_tail_ir(rng, sr, 2.5, [(0.21, 0.5), (0.47, 0.35), (0.8, 0.2)])
    wet = fftconv(y, ir)[:len(y)]
    return 0.45 * norm(y) + 0.8 * norm(wet)


@reg("sfx/helicopter_far.wav")
def helicopter_far(rng):
    sr = SR
    dur = 8.0
    n = ns(dur)
    t = tv(n)
    c, v, d0, tc = 343.0, 58.0, 260.0, 4.3
    tau = t.copy()
    for _ in range(5):
        r = np.sqrt((v * (tau - tc)) ** 2 + d0 * d0)
        tau = t - r / c
    x = v * (tau - tc)
    r = np.sqrt(x * x + d0 * d0)
    att = d0 / r
    out = np.zeros(n)
    bpf = 18.5
    k = np.arange(int(math.floor(tau[0] * bpf)) - 1, int(math.ceil(tau[-1] * bpf)) + 2)
    te = k / bpf
    re = np.sqrt((v * (te - tc)) ** 2 + d0 * d0)
    tr = te + re / c
    m = ns(0.06)
    kers = []
    for _ in range(4):
        e = lp(rng.standard_normal(m) * np.exp(-tv(m) / 0.006), 900)
        e += 0.6 * norm(modal(sr, 0.06, [(rng.uniform(100, 130), 0.02, 1.0), (rng.uniform(240, 280), 0.012, .4)]))
        kers.append(norm(e))
    xe = v * (te - tc)
    g = (d0 / re) * (1 + 0.45 * np.clip(-xe / re, -1, 1)) * (1 + 0.1 * rng.standard_normal(len(te)))
    slaps = scatter(n, kers, (tr * sr).astype(np.int64), g, np.arange(len(te)) % 4, wrap=False)
    out += norm(slaps)
    ftail = 92.0
    ph = TAU * ftail * tau
    tailr = harmonics(ph, np.full(n, ftail), sr, 1.1, kmax=14) * att
    out += 0.18 * norm(tailr)
    turb = np.sin(TAU * 2350.0 * tau) * att ** 2
    out += 0.03 * turb
    wash = lp(rng.standard_normal(n), 500) * att
    out += 0.2 * norm(wash)
    # air absorption (distance-dependent low-pass)
    tt_ = t

    def mask(f, tt):
        rr = np.interp(tt, tt_, r)
        fc = 500 + 2600 * (d0 / rr) ** 2
        return m_lp(f, fc, 2)
    out = stft_filter(out, sr, mask, nfft=1024, hop=256)
    out = out + 0.5 * np.concatenate([np.zeros(ns(0.009)), out[:-ns(0.009)]])  # ground reflection
    ir = make_ir(sr, 1.8, rng, pre=0.03, damp=0.8, er=3, attack=0.03)
    out = reverb(out, ir, 0.25)
    return fades(out, sr, 0.8, 0.8), dict(trim_db=-80)


@reg("sfx/dog_bark_far.wav")
def dog_bark_far(rng):
    sr = SR
    n = ns(4.0)
    dry = np.zeros(n)
    for t0 in (0.1, 0.55, 0.82, 1.9):
        d = rng.uniform(0.14, 0.19)
        m = ns(d)
        tt = tv(m) / d
        f0 = np.interp(tt, [0, .15, 1], [500, 620, 360]) * rng.uniform(.95, 1.05)
        amp = np.interp(tt, [0, .05, .35, 1], [0, 1, .7, 0])
        b = voice(rng, m, sr, f0, amp, [(0, "u"), (d * .25, "a"), (d, "aw")], fscale=1.25, bw=1.8, tilt=0.9,
                  jitter=.04, shimmer=.15, rough=.7, rough_rate=60, noise=.6, lpf=6000)
        b = sat(norm(b), 3.0, 0.15)
        add(dry, ns(t0), rng.uniform(.75, 1.0) * b)
    dry = lp(dry, 1800, sr)
    ir = urban_tail_ir(rng, sr, 2.0, [(0.19, 0.5), (0.43, 0.35), (0.7, 0.2)])
    wet = fftconv(dry, ir)[:n]
    return 0.5 * norm(dry) + 0.75 * norm(wet)


# =============================================================================
# AMBIENT LOOPS
# =============================================================================

def drop_kernels(rng, sr, count, kind):
    ks = []
    for _ in range(count):
        if kind == "tick":
            m = ns(rng.uniform(0.002, 0.006), sr)
            k = rng.standard_normal(m) * np.exp(-tv(m, sr) / rng.uniform(0.0006, 0.0018))
            k = bq(k, "bp", loguni(rng, 1800, 8000), rng.uniform(0.8, 2.5), sr)
        elif kind == "plink":
            k = bubble(sr, loguni(rng, 1200, 3800), rng.uniform(0.004, 0.012), rng.uniform(1.5, 3.5))
        elif kind == "tap":
            m = ns(0.04, sr)
            k = lp(rng.standard_normal(m) * np.exp(-tv(m, sr) / rng.uniform(0.004, 0.012)), loguni(rng, 500, 1500), sr)
        else:  # stream bubble
            k = bubble(sr, loguni(rng, 350, 1200), rng.uniform(0.006, 0.02), rng.uniform(1.0, 2.5))
        ks.append(norm(k))
    return ks


def scatter_layer(rng, sr, n, kernels, rate, amp_pow=3.0, width=1.0, amp_env=None):
    k = rng.poisson(rate * n / sr)
    pos = rng.integers(0, n, k)
    a = rng.random(k) ** amp_pow
    if amp_env is not None:
        a = a * amp_env[pos]
    g = pan(rng.uniform(-width, width, k)) * a[None, :]
    kidx = rng.integers(0, len(kernels), k)
    return scatter(n, kernels, pos, g, kidx, wrap=True)


def rain_loop(heavy):
    def fn(rng):
        sr = SR
        L = 20.0
        n = ns(L, sr)
        inten = 1 + 0.12 * lfo_noise(rng, n, sr, 0.15, circular=True)
        bed = colored(rng, n, sr, -1.0, ch=2)
        bed = sfilt(bed, sr, lambda f: m_hp(f, 500, 2) * m_lp(f, 9500, 2) * m_peak(f, 4800, 0.7, 4), circular=True) * inten
        low = colored(rng, n, sr, -4.5, ch=2)
        low = sfilt(low, sr, lambda f: m_lp(f, 450, 2) * m_hp(f, 40, 2), circular=True) * inten
        ticks = scatter_layer(rng, sr, n, drop_kernels(rng, sr, 32, "tick"), 5000 if heavy else 1800, 3.0, 1.0, inten)
        plinks = scatter_layer(rng, sr, n, drop_kernels(rng, sr, 20, "plink"), 90 if heavy else 30, 2.5, 1.0)
        taps = scatter_layer(rng, sr, n, drop_kernels(rng, sr, 16, "tap"), 1500 if heavy else 350, 2.5, 1.0, inten)
        out = 0.55 * nrms(bed) + 0.25 * nrms(low) + 0.9 * nrms(ticks) + 0.25 * nrms(plinks) + 0.45 * nrms(taps)
        if heavy:
            stream = scatter_layer(rng, sr, n, drop_kernels(rng, sr, 24, "stream"), 260, 2.0, 0.5)
            stream = stream * np.array([[1.0], [0.55]])
            roar = colored(rng, n, sr, -5.0, ch=2)
            roar = sfilt(roar, sr, lambda f: m_lp(f, 900, 2) * m_hp(f, 50, 2), circular=True)
            out = out + 0.3 * nrms(stream) + 0.6 * nrms(roar) * inten
        ir = make_ir(sr, 1.0, rng, ch=2, pre=0.01, damp=0.7, er=4)
        out = reverb(out, ir, 0.25, circular=True)
        return out
    return fn


reg_fn("ambient/rain_loop.wav", rain_loop(False), "loop")
reg_fn("ambient/heavy_rain_loop.wav", rain_loop(True), "loop")


@reg("ambient/wind_loop.wav", "loop")
def wind_loop(rng):
    sr = SR
    L = 24.0
    n = ns(L, sr)
    tt = tv(n, sr)
    g1 = lfo_noise(rng, n, sr, 0.09, circular=True)
    g2 = lfo_noise(rng, n, sr, 0.25, circular=True)
    gust = np.exp(0.38 * g1 + 0.14 * g2)
    gust /= gust.mean()
    wh = lfo_noise(rng, n, sr, 0.05, circular=True)
    out = np.zeros((2, n))
    for c in range(2):
        x = colored(rng, n, sr, -3.0)
        lag = ns(0.35 * c, sr)
        gc = np.roll(gust, lag)
        whc = np.roll(wh, lag)

        def mask(f, t, gc=gc, whc=whc):
            gg = np.interp(t, tt, gc)
            fc = 280 * gg ** 0.9
            fw = 620 * np.exp(0.25 * np.interp(t, tt, whc)) * gg ** 0.3
            body = m_glog(f, fc, 1.2)
            rumble = 0.6 * m_lp(f, 160, 2)
            whistle = 0.5 * np.clip(gg - 0.7, 0, None) * (m_glog(f, fw, 0.06) + 0.5 * m_glog(f, fw * 1.9, 0.05))
            hiss = 0.04 * m_hp(f, 1500, 1) * m_lp(f, 6000, 2)
            return body + rumble + whistle + hiss
        y = stft_filter(x, sr, mask, nfft=2048, hop=512, circular=True)
        y *= 0.35 + 0.65 * gc ** 0.9
        leaves = hp(colored(rng, n, sr, 0), 2500, sr) * np.clip(gc - 0.9, 0, None) ** 1.5
        leaves *= np.clip(1 + 0.8 * lfo_noise(rng, n, sr, 15, circular=True), 0, None)
        out[c] = nrms(y) + 0.15 * nrms(leaves)
    return out


def cricket_chirp(sr, fc, npulse, pulse_dur, pulse_gap):
    m = ns(npulse * (pulse_dur + pulse_gap) + 0.02, sr)
    out = np.zeros(m)
    pm = ns(pulse_dur, sr)
    t = tv(pm, sr)
    for i in range(npulse):
        f = fc * (1 - 0.03 * t / pulse_dur)
        p = np.sin(TAU * np.cumsum(f) / sr) * np.sin(np.pi * np.arange(pm) / pm) ** 2 * (0.8 + 0.2 * (i == 1))
        add(out, ns(i * (pulse_dur + pulse_gap), sr), p)
    return out


@reg("ambient/night_loop.wav", "loop")
def night_loop(rng):
    sr = SR
    L = 24.0
    n = ns(L, sr)
    out = np.zeros((2, n))
    for i in range(7):
        fc = rng.uniform(3900, 5100)
        period_guess = rng.uniform(0.55, 1.1)
        cnt = int(round(L / period_guess))
        period = L / cnt
        chirp = cricket_chirp(sr, fc, int(rng.integers(3, 6)), rng.uniform(0.012, 0.02), rng.uniform(0.012, 0.02))
        dist = rng.uniform(0.25, 1.0)
        chirp = lp(chirp, 7000 * dist + 2500, sr) * dist
        g = pan(rng.uniform(-0.9, 0.9))
        off = rng.uniform(0, period)
        swell = 0.7 + 0.3 * plfo(n, sr, rng.uniform(0.03, 0.1), rng.uniform(0, TAU))
        for j in range(cnt):
            t0 = off + j * period + rng.normal(0, period * 0.03)
            p = ns(t0, sr) % n
            add(out, p, chirp * swell[p], g, wrap=True)
    # tree-cricket trill (continuous)
    tt = tv(n, sr)
    for fc, am, pn, lvl in ((2880.0, 46.0, -0.6, 0.35), (3320.0, 52.0, 0.5, 0.25)):
        fq = round(fc * L) / L
        amq = round(am * L) / L
        trill = np.sin(TAU * fq * tt) * (0.5 + 0.5 * np.sin(TAU * amq * tt)) ** 3
        trill *= 0.6 + 0.4 * plfo(n, sr, 0.07, rng.uniform(0, TAU))
        out += lvl * pan(pn)[:, None] * trill[None, :]
    # distant katydid-like rasps
    kat = np.zeros(n)
    m = ns(0.05, sr)
    rasp = bp(rng.standard_normal(m), 7000, 2.0, sr) * np.sin(np.pi * np.arange(m) / m)
    per = L / int(round(L / 1.4))
    for j in range(int(round(L / per))):
        for q in range(3):
            add(kat, ns(j * per + q * 0.11, sr), rasp, wrap=True)
    out += 0.12 * pan(0.7)[:, None] * norm(kat)[None, :]
    # owl
    hoot = np.zeros(n)
    for t0, f in ((9.0, 370), (9.75, 360), (10.15, 352), (19.5, 395)):
        hm = ns(0.38, sr)
        th = tv(hm, sr)
        h = np.sin(TAU * np.cumsum(f * (1 - 0.06 * th / 0.38)) / sr) * np.sin(np.pi * np.arange(hm) / hm) ** 1.5
        h += 0.08 * np.sin(2 * TAU * np.cumsum(f * (1 - 0.06 * th / 0.38)) / sr) * np.sin(np.pi * np.arange(hm) / hm) ** 2
        add(hoot, ns(t0, sr), h, wrap=True)
    out += 0.12 * pan(-0.4)[:, None] * norm(hoot)[None, :]
    wind = colored(rng, n, sr, -4.5, ch=2)
    wind = sfilt(wind, sr, lambda f: m_lp(f, 350, 2) * m_hp(f, 40, 2), circular=True)
    wind *= np.exp(0.4 * lfo_noise(rng, n, sr, 0.08, circular=True))
    out = norm(out) + 0.12 * norm(wind)
    ir = make_ir(sr, 1.6, rng, ch=2, pre=0.02, damp=0.6, er=4)
    return reverb(out, ir, 0.35, circular=True)


def bird_phrase(rng, sr, species):
    """Short synthetic bird phrase (FM chirps / trills)."""
    out = np.zeros(ns(2.5, sr))
    t0 = 0.0
    if species == 0:     # descending whistles
        for i in range(int(rng.integers(3, 6))):
            d = rng.uniform(0.08, 0.14)
            m = ns(d, sr)
            tt = tv(m, sr) / d
            f = np.interp(tt, [0, 1], [rng.uniform(3800, 4500), rng.uniform(2600, 3200)]) * (1 - 0.04 * i)
            s = np.sin(TAU * np.cumsum(f) / sr) * np.sin(np.pi * tt) ** 1.5
            add(out, ns(t0, sr), s)
            t0 += d + rng.uniform(0.05, 0.1)
    elif species == 1:   # trill
        d = rng.uniform(0.5, 0.8)
        m = ns(d, sr)
        tt = tv(m, sr)
        f = rng.uniform(4200, 5200) + 600 * np.sin(TAU * rng.uniform(22, 30) * tt)
        s = np.sin(TAU * np.cumsum(f) / sr) * np.sin(np.pi * tt / d) ** 0.8 * (0.5 + 0.5 * np.sin(TAU * 26 * tt))
        add(out, 0, s)
    else:                # two-note call
        for i in range(2):
            d = 0.18
            m = ns(d, sr)
            tt = tv(m, sr) / d
            base = rng.uniform(2400, 2900) * (1.25 if i == 0 else 1.0)
            f = base * (1 + 0.05 * np.sin(np.pi * tt))
            s = np.sin(TAU * np.cumsum(f) / sr) * np.sin(np.pi * tt) ** 2
            s += 0.15 * np.sin(2 * TAU * np.cumsum(f) / sr) * np.sin(np.pi * tt) ** 2
            add(out, ns(t0, sr), s)
            t0 += d + 0.08
    return out


def crow_caw(rng, sr):
    d = rng.uniform(0.3, 0.42)
    m = ns(d, sr)
    tt = tv(m, sr) / d
    f0 = np.interp(tt, [0, .2, 1], [560, 640, 470])
    amp = np.interp(tt, [0, .06, .6, 1], [0, 1, .7, 0])
    y = voice(rng, m, sr, f0, amp, [(0, "a"), (d, "aw")], fscale=1.55, bw=2.0, tilt=0.9, jitter=.05, shimmer=.25,
              rough=1.0, rough_rate=70, noise=.7, sub=.3, lpf=6000)
    return sat(norm(y), 2.5, 0.1)


@reg("ambient/day_loop.wav", "loop")
def day_loop(rng):
    sr = SR
    L = 24.0
    n = ns(L, sr)
    out = np.zeros((2, n))
    g = np.exp(0.5 * lfo_noise(rng, n, sr, 0.1, circular=True))
    wind = colored(rng, n, sr, -3.5, ch=2)
    wind = sfilt(wind, sr, lambda f: m_glog(f, 380, 1.3) + 0.4 * m_lp(f, 150), circular=True) * g
    leaves = sfilt(colored(rng, n, sr, 0, ch=2), sr, lambda f: m_hp(f, 2500, 2) * m_lp(f, 8000, 2), circular=True)
    leaves *= np.clip(g - 0.8, 0, None) ** 1.5 * np.clip(1 + 0.8 * lfo_noise(rng, n, sr, 12, circular=True), 0, None)
    birds = np.zeros((2, n))
    events = [(1.2, 0), (2.6, 0), (5.5, 1), (8.6, 2), (10.4, 0), (12.9, 1), (15.0, 2), (18.1, 0), (19.8, 1), (21.6, 2), (23.0, 0)]
    for t0, sp in events:
        ph = bird_phrase(rng, sr, sp)
        dist = rng.uniform(0.3, 0.8)
        ph = lp(ph, 3000 + 5000 * dist, sr) * dist
        add(birds, ns(t0 + rng.uniform(-.2, .2), sr), ph, pan(rng.uniform(-0.9, 0.9)), wrap=True)
    crows = np.zeros((2, n))
    for t0 in (6.8, 7.35, 7.95, 16.4, 17.0):
        add(crows, ns(t0, sr), crow_caw(rng, sr), pan(0.6 if t0 < 12 else -0.5), wrap=True)
    crows = sfilt(crows, sr, lambda f: m_lp(f, 2500, 2), circular=True)
    out = 0.5 * nrms(wind) + 0.12 * nrms(leaves) + 0.6 * norm(birds) + 0.45 * norm(crows)
    ir = make_ir(sr, 1.8, rng, ch=2, pre=0.03, damp=0.6, er=4)
    return reverb(out, ir, 0.4, circular=True)


@reg("ambient/indoor_loop.wav", "loop")
def indoor_loop(rng):
    sr = SR
    L = 20.0
    n = ns(L, sr)
    tt = tv(n, sr)
    room = colored(rng, n, sr, -4.0)
    room = sfilt(room, sr, lambda f: m_lp(f, 700, 2) * m_hp(f, 30, 2) + 0.05 * m_hp(f, 2000), circular=True)
    hum = np.zeros(n)
    for k, a in ((1, .25), (2, 1.0), (3, .45), (4, .3), (5, .15), (6, .12), (8, .06), (10, .04)):
        hum += a * np.sin(TAU * 60.0 * k * tt + rng.uniform(0, TAU))
    hum *= 1 + 0.06 * plfo(n, sr, 0.15) + 0.03 * lfo_noise(rng, n, sr, 2.0, circular=True)
    fan = sfilt(colored(rng, n, sr, -2.0), sr, lambda f: m_bp(f, 260, 1.5) + 0.3 * m_bp(f, 1400, 2.0), circular=True)
    rattle = np.sin(TAU * 120.0 * tt) * (0.5 + 0.5 * plfo(n, sr, 0.4)) ** 6
    out = 0.6 * nrms(room) + 0.35 * nrms(hum) + 0.25 * nrms(fan) + 0.05 * rattle
    return out


@reg("ambient/fire_loop.wav", "loop")
def fire_loop(rng):
    sr = SR
    L = 20.0
    n = ns(L, sr)
    flick = np.exp(0.5 * lfo_noise(rng, n, sr, 3.0, circular=True))
    roar = colored(rng, n, sr, -6.0, ch=2)
    roar = sfilt(roar, sr, lambda f: m_lp(f, 280, 2) * m_hp(f, 35, 2), circular=True) * flick
    flutter = sfilt(colored(rng, n, sr, -2.0, ch=2), sr, lambda f: m_bp(f, 450, 0.8), circular=True)
    flutter *= np.clip(1 + 0.9 * lfo_noise(rng, n, sr, 11, circular=True), 0, None)
    hiss = sfilt(colored(rng, n, sr, 0, ch=2), sr, lambda f: m_bp(f, 4000, 0.6), circular=True)
    hiss *= np.exp(0.6 * lfo_noise(rng, n, sr, 1.5, circular=True))
    pops = []
    for _ in range(24):
        m = ns(rng.uniform(0.003, 0.012), sr)
        k = rng.standard_normal(m) * np.exp(-tv(m, sr) / rng.uniform(0.0005, 0.002))
        pops.append(norm(bq(k, "bp", loguni(rng, 1200, 6000), rng.uniform(0.7, 2.0), sr)))
    pl = scatter_layer(rng, sr, n, pops, 14, 2.0, 0.8)
    clusters = np.zeros((2, n))
    for t0 in poisson_times(rng, 1.6, 0, L):
        m = ns(rng.uniform(0.02, 0.08), sr)
        cl = bp(crackle(rng, m, sr, rng.uniform(200, 600), None, 1.0), loguni(rng, 1500, 5000), 1.0, sr)
        add(clusters, ns(t0, sr), cl, pan(rng.uniform(-.7, .7)) * rng.uniform(.3, 1), wrap=True)
    out = 0.7 * nrms(roar) + 0.35 * nrms(flutter) + 0.12 * nrms(hiss) + 0.5 * norm(pl) * 2.0 + 0.35 * norm(clusters) * 2.0
    ir = make_ir(sr, 0.8, rng, ch=2, pre=0.008, damp=0.6, er=4)
    return reverb(out, ir, 0.15, circular=True)


@reg("ambient/car_engine_loop.wav", "loop")
def car_engine_loop(rng):
    sr = SR
    L = 20.0
    n = ns(L, sr)
    nf = 568
    ff = nf / L
    cyl = np.array([1.0, 0.86, 0.95, 0.8])
    times = np.arange(nf) / ff + rng.normal(0, 0.00012, nf)
    gains = cyl[np.arange(nf) % 4] * (1 + 0.05 * rng.standard_normal(nf))
    kernels = []
    for c in range(4):
        m = ns(0.09, sr)
        exc = lp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.003), 1300, sr)
        ir = modal(sr, 0.09, [(f * rng.uniform(.97, 1.03), d, a) for f, d, a in
                              [(92, 0.025, 1.0), (176, 0.018, .6), (352, 0.012, .35), (690, 0.007, .25), (1310, 0.004, .15)]], rng)
        kernels.append(norm(fftconv(exc, ir)[:m]))
    pos = (times * sr).astype(np.int64)
    eng = scatter(n, kernels, pos, gains, np.arange(nf) % 4, wrap=True)
    tick_k = [metal_click(rng, sr, (3200, 5100, 7000), 0.003, 0.02, 0.0002, 0.2)]
    tpos = (np.arange(nf * 2) / (ff * 2) * sr).astype(np.int64) + ns(0.004, sr)
    ticks = scatter(n, tick_k, tpos, 0.5 + 0.2 * rng.random(nf * 2), np.zeros(nf * 2, int), wrap=True)
    tt = tv(n, sr)
    whine = np.sin(TAU * (round(1180 * L) / L) * tt) + 0.4 * np.sin(TAU * (round(2360 * L) / L) * tt)
    intake = sfilt(colored(rng, n, sr, -2.0), sr, lambda f: m_bp(f, 600, 0.9), circular=True)
    intake *= (0.5 + 0.5 * np.cos(TAU * ff * tt)) ** 2
    out = nrms(eng) + 0.06 * nrms(ticks) + 0.012 * whine + 0.12 * nrms(intake)
    out = sfilt(out, sr, lambda f: m_lp(f, 3500, 2), circular=True)
    return sat(norm(out), 1.5, 0.05)


@reg("ambient/generator_loop.wav", "loop")
def generator_loop(rng):
    sr = SR
    L = 20.0
    n = ns(L, sr)
    nf = 600
    ff = nf / L
    times = np.arange(nf) / ff + rng.normal(0, 0.0002, nf)
    kernels = []
    for c in range(4):
        m = ns(0.06, sr)
        exc = lp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.002), 2500, sr)
        ir = modal(sr, 0.06, [(f * rng.uniform(.97, 1.03), d, a) for f, d, a in
                              [(120, 0.015, 1.0), (240, 0.012, .7), (480, 0.008, .5), (950, 0.005, .4), (1800, 0.003, .3)]], rng)
        kernels.append(norm(fftconv(exc, ir)[:m]))
    pos = (times * sr).astype(np.int64)
    eng = scatter(n, kernels, pos, 1 + 0.07 * rng.standard_normal(nf), rng.integers(0, 4, nf), wrap=True)
    rk = [norm(modal(sr, 0.12, [(f * rng.uniform(.95, 1.05), d, a) for f, d, a in
                                [(240, 0.05, 1.0), (410, 0.04, .8), (780, 0.03, .6), (1350, 0.02, .4)]], rng)) for _ in range(3)]
    rattle = scatter(n, rk, pos + ns(0.003, sr), rng.random(nf) ** 2, rng.integers(0, 3, nf), wrap=True)
    tt = tv(n, sr)
    hum = 0.8 * np.sin(TAU * 60 * tt) + 0.5 * np.sin(TAU * 120 * tt) + 0.3 * np.sin(TAU * 180 * tt) + 0.1 * np.sin(TAU * 360 * tt)
    fan = sfilt(colored(rng, n, sr, -1.0), sr, lambda f: m_bp(f, 900, 0.7) + 0.5 * m_bp(f, 3000, 1.0), circular=True)
    out = nrms(eng) + 0.35 * nrms(rattle) + 0.12 * nrms(hum) + 0.25 * nrms(fan)
    out = sfilt(out, sr, lambda f: m_lp(f, 5000, 2), circular=True)
    return sat(norm(out), 1.8, 0.05)


def periodic_osc(f, sr, harm_tilt=1.0, odd=True, kmax=40):
    """Phase-continuous oscillator whose total cycle count over the array is an integer (seamless)."""
    n = len(f)
    c = np.sum(f) / sr
    f = f * (round(c) / c)
    ph = TAU * (np.cumsum(f) - f[0]) / sr
    return harmonics(ph, f, sr, harm_tilt, kmax=kmax, odd=odd)


@reg("ambient/house_alarm_loop.wav", "loop")
def house_alarm_loop(rng):
    sr = SR
    L = 20.0
    n = ns(L, sr)
    tt = tv(n, sr)
    per = 0.5
    u = np.mod(tt, per) / per
    f = 1100 * (2100 / 1100) ** (u ** 0.8)
    f = np.convolve(np.concatenate([f[-64:], f, f[:64]]), np.hanning(129) / np.hanning(129).sum(), "same")[64:-64]
    s = periodic_osc(f, sr, 1.0, odd=True, kmax=15)
    s = sfilt(s, sr, lambda fr: m_peak(fr, 2300, 1.5, 6) * m_peak(fr, 3500, 2, 4) * m_lp(fr, 4200, 2) * m_hp(fr, 600, 2), circular=True)
    s = sat(norm(s), 1.5)
    s = sfilt(s, sr, lambda fr: m_lp(fr, 2800, 2), circular=True)
    ir = make_ir(sr, 1.4, rng, ch=1, pre=0.02, damp=0.7, er=5, er_span=0.06)
    return reverb(s, ir, 0.5, circular=True)


def horn_tone(sr, n):
    t = tv(n, sr)
    out = np.zeros(n)
    for f in (412.0, 518.0):
        out += harmonics(TAU * f * t, np.full(n, f), sr, 0.9, kmax=24)
    return out


@reg("ambient/car_alarm_loop.wav", "loop")
def car_alarm_loop(rng):
    sr = SR
    L = 20.0
    seg = 4.0
    n = ns(L, sr)
    tt = tv(n, sr)
    f = np.zeros(n)
    gate = np.zeros(n)
    horn_gate = np.zeros(n)
    for i in range(5):
        a, b = ns(i * seg, sr), ns((i + 1) * seg, sr)
        t = tt[a:b] - i * seg
        if i == 0:      # whoop up
            u = np.mod(t, 0.4) / 0.4
            f[a:b] = 700 * (1700 / 700) ** u
            gate[a:b] = 1
        elif i == 1:    # warble
            f[a:b] = 1225 + 225 * np.tanh(4 * np.sin(TAU * 6 * t))
            gate[a:b] = 1
        elif i == 2:    # horn honks
            f[a:b] = 1000
            horn_gate[a:b] = (np.mod(t, 0.5) < 0.25).astype(float)
        elif i == 3:    # fast chirps
            f[a:b] = 2100
            gate[a:b] = (np.mod(t, 0.1) < 0.05).astype(float)
        else:           # yelp down
            u = np.mod(t, 0.25) / 0.25
            f[a:b] = 1800 * (800 / 1800) ** u
            gate[a:b] = 1
    k = np.hanning(ns(0.006, sr))
    k /= k.sum()
    gate = circconv(gate, k)
    horn_gate = circconv(horn_gate, k)
    f = circconv(f, np.hanning(41) / np.hanning(41).sum())
    s = periodic_osc(f, sr, 1.0, odd=True, kmax=12) * gate
    s = sfilt(s, sr, lambda fr: m_peak(fr, 2200, 1.5, 6) * m_lp(fr, 4500, 2) * m_hp(fr, 500, 2), circular=True)
    h = horn_tone(sr, n) * horn_gate
    h = sfilt(h, sr, lambda fr: m_peak(fr, 850, 1.2, 8) * m_peak(fr, 1700, 1.5, 6) * m_lp(fr, 4500, 2) * m_hp(fr, 300, 2), circular=True)
    out = sat(norm(nrms(s) + 0.8 * nrms(h)), 1.6)
    out = sfilt(out, sr, lambda fr: m_lp(fr, 3500, 2), circular=True)
    ir = make_ir(sr, 1.4, rng, ch=1, pre=0.02, damp=0.7, er=5, er_span=0.06)
    return reverb(out, ir, 0.45, circular=True)


@reg("ambient/breath_tired_loop.wav", "loop")
def breath_tired_loop(rng):
    sr = SR
    cycles = 8
    lens = rng.uniform(0.92, 1.08, cycles)
    L = 9.6
    lens = lens / lens.sum() * L
    n = ns(L, sr)
    out = np.zeros(n)
    t0 = 0.0
    for i, cl in enumerate(lens):
        ins, exs = cl * 0.4, cl * 0.52
        m = ns(ins, sr)
        e = np.sin(np.pi * np.arange(m) / m) ** 1.5
        inh = voice(rng, m, sr, 120.0, e, [(0, "h"), (ins, "e")], fscale=1.0, bw=1.8, noise=1.0, voiced=0.0, hpf=300, lpf=7000)
        add(out, ns(t0, sr), 0.7 * norm(inh) * rng.uniform(.85, 1), wrap=True)
        m = ns(exs, sr)
        e = env_pts(m, sr, [(0, 0), (exs * .2, 1), (exs, 0)])
        vo = 0.12 if i % 3 == 1 else 0.0
        exh = voice(rng, m, sr, 105.0, e, [(0, "h"), (exs, "uh")], fscale=0.95, bw=1.6, noise=1.0, voiced=vo,
                    hpf=200, lpf=5000)
        add(out, ns(t0 + ins + 0.03, sr), norm(exh) * rng.uniform(.85, 1), wrap=True)
        t0 += cl
    return out


@reg("ambient/heartbeat_loop.wav", "loop")
def heartbeat_loop(rng):
    sr = SR
    L = 8.0
    beats = 12
    n = ns(L, sr)
    out = np.zeros(n)
    per = L / beats
    for b in range(beats):
        for off, f0, f1, dec, a in ((0.0, 70, 42, 0.07, 1.0), (0.29, 85, 55, 0.05, 0.65)):
            m = ns(0.35, sr)
            t = tv(m, sr)
            f = f1 + (f0 - f1) * np.exp(-t / 0.03)
            th = np.sin(TAU * np.cumsum(f) / sr) * env_ad(m, sr, 0.008, dec)
            nz = lp(rng.standard_normal(m), 120, sr) * env_ad(m, sr, 0.005, dec * 0.6)
            add(out, ns(b * per + off, sr), a * (norm(th) + 0.3 * norm(nz)) * rng.uniform(.93, 1), wrap=True)
    return sfilt(out, sr, lambda f: m_lp(f, 180, 2), circular=True)


# =============================================================================
# MUSIC
# =============================================================================

NOTE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi(name: str) -> int:
    m = re.match(r"([A-G])([#b]?)(-?\d)$", name)
    k = NOTE[m[1]] + (1 if m[2] == "#" else -1 if m[2] == "b" else 0)
    return 12 * (int(m[3]) + 1) + k


def hz(x) -> float:
    m = midi(x) if isinstance(x, str) else x
    return 440.0 * 2 ** ((m - 69) / 12)


@lru_cache(maxsize=None)
def _piano(mid: int, velq: int, sr: int, seed: int):
    rng = np.random.default_rng(seed)
    f = hz(mid)
    vel = velq / 100.0
    T = float(np.clip(3.0 + 5.0 * (130 / f) ** 0.6, 2.5, 8.0))
    n = ns(T, sr)
    t = tv(n, sr)
    B = 0.00025 * (f / 130) ** 0.8
    bright = 0.3 + 0.7 * vel
    out = np.zeros(n)
    for k in range(1, 21):
        fk = k * f * math.sqrt(1 + B * k * k)
        if fk > min(0.45 * sr, 9000):
            break
        a = (1.0 / k) * math.exp(-(k - 1) / (1.5 + 5.0 * bright))
        if k % 7 == 0:
            a *= 0.3
        tau1 = 0.45 * (130 / f) ** 0.5 / (1 + 0.25 * (k - 1))
        tau2 = 4.0 * (130 / f) ** 0.5 / (1 + 0.12 * (k - 1))
        env = 0.55 * np.exp(-t / tau1) + 0.45 * np.exp(-t / tau2)
        d = 1 + rng.uniform(0.0002, 0.0008)
        s = np.sin(TAU * fk * t + rng.uniform(0, TAU)) + 0.85 * np.sin(TAU * fk * d * t + rng.uniform(0, TAU))
        out += a * env * s
    I = 1.0 * vel * np.exp(-t / 0.3)
    out += 0.2 * np.sin(TAU * f * t + I * np.sin(TAU * f * t)) * np.exp(-t / (1.5 * (130 / f) ** 0.4))
    out *= 1 - np.exp(-t / 0.004)
    m = ns(0.03, sr)
    out[:m] += 0.05 * vel * lp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.006), 1500, sr) * peak(out)
    out = fades(out, sr, 0, 0.3)
    return norm(out) * vel


def piano(note, vel, sr=SR_MUS):
    mid = midi(note) if isinstance(note, str) else note
    velq = int(round(vel * 100))
    return _piano(mid, velq, sr, mid * 1000 + velq)


def wavetable(amps, size=4096):
    k = np.arange(1, len(amps) + 1)
    ph = TAU * np.arange(size) / size
    return (np.asarray(amps)[:, None] * np.sin(k[:, None] * ph[None, :])).sum(0)


def wt_play(table, cycles):
    size = len(table)
    idx = np.mod(cycles, 1.0) * size
    i0 = idx.astype(np.int64)
    fr = idx - i0
    return table[i0] * (1 - fr) + table[(i0 + 1) % size] * fr


def pad_note(rng, f, dur, sr=SR_MUS, att=2.5, rel=3.5, bright=0.25, voices=3, det=7.0, vib=0.0):
    n = ns(dur + rel, sr)
    t = tv(n, sr)
    K = int(min(28, 0.45 * sr / f))
    k = np.arange(1, K + 1)
    tab = wavetable((1.0 / k) * np.exp(-(k - 1) * (1 - bright) * 0.45))
    out = np.zeros((2, n))
    for c in range(2):
        for v in range(voices):
            cents = rng.uniform(-det, det)
            fq = f * 2 ** (cents / 1200)
            cyc = fq * t + rng.random()
            if vib:
                cyc = cyc + vib * fq / (TAU * 4.7) * np.sin(TAU * 4.7 * t + rng.uniform(0, TAU)) / fq * fq * 0.001
            out[c] += wt_play(tab, cyc)
    e = np.ones(n)
    a = ns(att, sr)
    e[:a] = np.sin(np.linspace(0, np.pi / 2, a)) ** 2
    s = ns(dur, sr)
    e[s:] = np.cos(np.linspace(0, np.pi / 2, n - s)) ** 2
    return out * e / voices


def drone_loop(rng, n, sr, freqs, nh=30, bright_hz=0.03, amp_hz=0.05, det=5.0, voices=2, tilt=1.0):
    """Evolving additive drone; all frequencies/LFOs have whole cycles over n -> seamless."""
    L = n / sr
    t = tv(n, sr)
    out = np.zeros((2, n))
    for f in freqs:
        K = int(min(nh, 0.4 * sr / f))
        k = np.arange(1, K + 1)
        dark = wavetable(k ** -tilt * np.exp(-(k - 1) * 0.45))
        brt = wavetable(k ** -tilt * np.exp(-(k - 1) * 0.12))
        for c in range(2):
            m = 0.5 + 0.5 * plfo(n, sr, bright_hz * rng.uniform(0.7, 1.3), rng.uniform(0, TAU))
            a = 0.75 + 0.25 * plfo(n, sr, amp_hz * rng.uniform(0.7, 1.3), rng.uniform(0, TAU))
            for v in range(voices):
                fq = round(f * 2 ** (rng.uniform(-det, det) / 1200) * L) / L
                cyc = fq * t + rng.random()
                out[c] += a * ((1 - m) * wt_play(dark, cyc) + m * wt_play(brt, cyc))
    return out / (len(freqs) * voices)


def ks_pluck(rng, f, dur, sr=SR_MUS, bright=0.5, damping=0.996):
    """Karplus-Strong string, computed in period-sized vector blocks, pitch-corrected by resampling."""
    N = int(sr / f)
    f_ks = sr / (N + 0.5)
    n = ns(dur, sr)
    m = int(n * f / f_ks) + N + 4
    y = np.zeros(m)
    exc = rng.uniform(-1, 1, N)
    sm = max(1, int((1 - bright) * 6))
    exc = np.convolve(exc, np.ones(sm) / sm, "same")
    exc = exc - np.roll(exc, max(1, int(N * 0.18)))
    y[:N] = exc
    y[N] = damping * 0.5 * y[0]
    s = N + 1
    while s < m:
        e = min(s + N, m)
        y[s:e] = damping * 0.5 * (y[s - N:e - N] + y[s - N - 1:e - N - 1])
        s = e
    pos = np.arange(n) * (f / f_ks)
    out = np.interp(pos, np.arange(m), y)
    body = modal(sr, 0.2, [(105, 0.05, 1.0), (205, 0.04, .7), (390, 0.03, .5)])
    out = out + 0.15 * fftconv(out, body)[:n] / (peak(body) * 20)
    out *= 1 - np.exp(-tv(n, sr) / 0.002)
    return fades(norm(out), sr, 0, 0.2)


def glass_bell(f, dur, sr=SR_MUS, vel=1.0):
    n = ns(dur, sr)
    t = tv(n, sr)
    I = 2.2 * np.exp(-t / 0.5) + 0.15
    y = np.sin(TAU * f * t + I * np.sin(TAU * f * 3.5 * t))
    y += 0.35 * np.sin(TAU * f * 2.76 * t) * np.exp(-t / 0.9)
    y += 0.15 * np.sin(TAU * f * 5.4 * t) * np.exp(-t / 0.4)
    y *= np.exp(-t / (dur * 0.35)) * (1 - np.exp(-t / 0.003))
    return fades(norm(y) * vel, sr, 0, 0.2)


def metal_swell(rng, f, dur, sr=SR_MUS, att=3.0, rel=4.0):
    n = ns(dur + rel, sr)
    t = tv(n, sr)
    out = np.zeros((2, n))
    for r, a in ((1, 1.0), (2.32, .7), (4.25, .5), (6.63, .35), (9.38, .2)):
        for c in range(2):
            fr = f * r * (1 + rng.uniform(-0.0015, 0.0015))
            trem = 0.7 + 0.3 * np.sin(TAU * rng.uniform(0.1, 0.4) * t + rng.uniform(0, TAU))
            out[c] += a * trem * np.sin(TAU * fr * t + rng.uniform(0, TAU))
    e = np.ones(n)
    aa = ns(att, sr)
    e[:aa] = np.sin(np.linspace(0, np.pi / 2, aa)) ** 2
    s = ns(dur, sr)
    e[s:] = np.cos(np.linspace(0, np.pi / 2, n - s)) ** 2
    return out * e


def thump(rng, sr, f0=80, f1=42, dec=0.18, click=0.2):
    m = ns(dec * 5, sr)
    t = tv(m, sr)
    f = f1 + (f0 - f1) * np.exp(-t / 0.03)
    s = np.sin(TAU * np.cumsum(f) / sr) * env_ad(m, sr, 0.003, dec)
    s += click * lp(rng.standard_normal(m) * np.exp(-t / 0.004), 1200, sr)
    return norm(s)


class Track:
    """Event-based stereo loop: events are folded onto the loop, reverb is circular."""

    def __init__(self, L, sr=SR_MUS, tail=10.0):
        self.L = L
        self.sr = sr
        self.n = ns(L, sr)
        self.buf = np.zeros((2, self.n + ns(tail, sr)))

    def put(self, t, sig, gain=1.0, pn=0.0):
        sig = np.asarray(sig)
        if sig.ndim == 1:
            add(self.buf, ns(t, self.sr), sig, gain * pan(pn))
        else:
            add(self.buf, ns(t, self.sr), sig * gain)

    def looped(self):
        return fold(self.buf, self.n)


def music_reverb(rng, x, sr, rt, wet, circular=True):
    ir = make_ir(sr, rt, rng, ch=2, pre=0.025, damp=0.55, er=8, er_span=0.08, er_gain=0.4, attack=0.02)
    return reverb(x, ir, wet, 1.0, circular=circular)


@reg("music/menu_theme.wav", "music", SR_MUS)
def menu_theme(rng):
    sr = SR_MUS
    L = 64.0
    chords = [("D2", ["D3", "F3", "A3"]), ("Bb1", ["Bb2", "D3", "F3"]), ("G1", ["G2", "Bb2", "D3"]),
              ("A1", ["A2", "C#3", "E3"]), ("D2", ["D3", "F3", "A3"]), ("F1", ["F2", "A2", "C3"]),
              ("G1", ["G2", "Bb2", "D3"]), ("A1", ["A2", "E3", "C#4"])]
    pianos = Track(L, sr)
    pads = Track(L, sr, tail=6)
    for i, (bass, tones) in enumerate(chords):
        T = i * 8.0
        pianos.put(T + 0.02, piano(midi(bass) + 12, 0.42), 1.0, -0.3)
        arp = [(1.0, tones[0], 12), (2.5, tones[1], 12), (4.0, tones[2], 12), (6.0, tones[1], 12)]
        if i % 2 == 1:
            arp = [(1.5, tones[2], 0), (3.0, tones[0], 12), (5.0, tones[1], 12)]
        for dt, nt, oc in arp:
            pianos.put(T + dt + rng.uniform(-0.03, 0.03), piano(midi(nt) + oc, rng.uniform(0.22, 0.32)), 1.0, 0.25)
        for nt in tones:
            pads.put(T, pad_note(rng, hz(nt), 7.0, sr, att=2.5, rel=3.0, bright=0.15, voices=2, det=6), 0.5)
    melody = [(16.5, "D5"), (19.0, "C5"), (20.5, "Bb4"), (22.0, "A4"), (25.0, "A4"), (26.5, "G4"), (28.5, "E4"),
              (33.0, "F4"), (34.5, "E4"), (36.0, "D4"), (38.5, "A4"), (41.0, "C5"), (43.0, "A4"), (44.5, "G4"),
              (46.0, "F4"), (49.0, "Bb4"), (50.5, "A4"), (52.0, "G4"), (54.5, "D5"), (57.0, "C#5"), (59.0, "E4"),
              (61.5, "A4")]
    for t0, nt in melody:
        pianos.put(t0 + rng.uniform(-0.02, 0.02), piano(nt, rng.uniform(0.35, 0.48)), 1.0, 0.1)
    n = pianos.n
    dr = drone_loop(rng, n, sr, [hz("D2"), hz("A2"), hz("D3")], nh=24, bright_hz=0.03, amp_hz=0.04)
    sub = np.sin(TAU * (round(hz("D1") * L) / L) * tv(n, sr)) * (0.7 + 0.3 * plfo(n, sr, 1 / 32))
    wash = sfilt(colored(rng, n, sr, -3, ch=2), sr, lambda f: m_glog(f, 500, 1.0), circular=True)
    wash *= 0.6 + 0.4 * plfo(n, sr, 1 / 16)
    p = music_reverb(rng, pianos.looped(), sr, 4.5, 0.55)
    mix = 0.9 * nrms(p) + 0.45 * nrms(dr) + 0.2 * nrms(pads.looped()) + 0.12 * sub[None, :] + 0.05 * nrms(wash)
    return music_reverb(rng, mix, sr, 3.0, 0.15)


@reg("music/explore_day.wav", "music", SR_MUS)
def explore_day(rng):
    sr = SR_MUS
    L = 64.0
    gt = Track(L, sr)
    pads = Track(L, sr, tail=6)
    sections = [(["A2", "E3", "A3", "C4", "B3", "E4"], ["A2", "C3", "E3", "B3"]),
                (["F2", "C3", "F3", "A3", "G3", "E4"], ["F2", "A2", "C3", "E3"]),
                (["C3", "G3", "C4", "E4", "D4", "G4"], ["C3", "E3", "G3", "D4"]),
                (["G2", "D3", "G3", "B3", "A3", "E4"], ["E2", "G2", "B2", "D3"])]
    for i, (notes, pad) in enumerate(sections):
        T = i * 16.0
        pat = [(0.0, 0), (0.75, 1), (1.5, 2), (2.25, 3), (5.5, 0), (6.25, 2), (7.0, 4), (8.5, 3),
               (11.0, 0), (11.75, 1), (12.5, 5), (14.0, 4)]
        for dt, j in pat:
            f = hz(notes[j])
            vel = rng.uniform(0.6, 0.9) * (1.0 if j == 0 else 0.75)
            gt.put(T + dt + rng.uniform(-0.04, 0.04), ks_pluck(rng, f, 4.0, sr, 0.3, 0.9965) * vel, 1.0,
                   rng.uniform(-0.4, 0.4))
        for nt in pad:
            pads.put(T, pad_note(rng, hz(nt), 14.0, sr, att=4.0, rel=4.0, bright=0.2, voices=2, det=5), 0.5)
    for t0, nt in ((9.0, "E5"), (25.0, "C5"), (41.0, "G5"), (57.5, "B4")):
        gt.put(t0, piano(nt, 0.3), 0.7, 0.3)
    n = gt.n
    dr = drone_loop(rng, n, sr, [hz("A1"), hz("E2")], nh=20, bright_hz=0.025, amp_hz=0.05)
    air = sfilt(colored(rng, n, sr, -3, ch=2), sr, lambda f: m_glog(f, 700, 1.2), circular=True)
    air *= 0.6 + 0.4 * plfo(n, sr, 1 / 24)
    g = sfilt(gt.looped(), sr, lambda f: m_lp(f, 4200, 2), circular=True)
    g = music_reverb(rng, g, sr, 3.5, 0.5)
    mix = 0.9 * nrms(g) + 0.3 * nrms(dr) + 0.3 * nrms(pads.looped()) + 0.05 * nrms(air)
    return music_reverb(rng, mix, sr, 2.5, 0.12)


@reg("music/explore_night.wav", "music", SR_MUS)
def explore_night(rng):
    sr = SR_MUS
    L = 64.0
    tr = Track(L, sr, tail=12)
    bells = [(2.0, "C#5"), (7.6, "G#5"), (13.3, "E5"), (18.7, "D#6"), (26.2, "B4"), (32.0, "F#5"), (36.4, "C#6"),
             (44.0, "G#5"), (48.9, "E5"), (56.0, "D#5"), (60.9, "B5")]
    for t0, nt in bells:
        tr.put(t0, glass_bell(hz(nt), 7.0, sr, rng.uniform(0.5, 0.8)), 1.0, rng.uniform(-0.6, 0.6))
    for t0, nt in ((10.7, "C#3"), (26.7, "A2"), (42.7, "E3"), (58.7, "G#2")):
        tr.put(t0, piano(nt, 0.35), 0.8, -0.2)
    sw = Track(L, sr, tail=8)
    for t0, f in ((5.0, hz("C#3")), (36.0, hz("D3"))):
        sw.put(t0, metal_swell(rng, f, 9.0, sr, 3.5, 5.0), 1.0)
    for t0 in (0.0, 16.0, 32.0, 48.0):
        sub = pad_note(rng, hz("C#1"), 10.0, sr, att=4, rel=4, bright=0.0, voices=1, det=0)
        sw.put(t0, sub, 0.8)
    n = tr.n
    dr = drone_loop(rng, n, sr, [hz("C#2"), hz("G#2"), hz("C#3")], nh=18, bright_hz=0.02, amp_hz=0.035, det=7)
    tt = tv(n, sr)
    hi = np.zeros((2, n))
    for nt, a in (("C#6", 1.0), ("D#6", 0.7)):
        f = round(hz(nt) * L) / L
        for c in range(2):
            hi[c] += a * np.sin(TAU * (f + c * 0.25 / L * 4) * tt) * (0.5 + 0.5 * plfo(n, sr, 1 / 18, c * 1.3)) ** 2
    wind = sfilt(colored(rng, n, sr, -3, ch=2), sr, lambda f: m_glog(f, 400, 1.0), circular=True)
    wind *= np.exp(0.5 * lfo_noise(rng, n, sr, 0.05, circular=True))
    b = music_reverb(rng, tr.looped(), sr, 6.0, 0.7)
    mix = 0.8 * nrms(b) + 0.45 * nrms(dr) + 0.35 * nrms(sw.looped()) + 0.04 * nrms(hi) + 0.08 * nrms(wind)
    mix = sfilt(mix, sr, lambda f: m_lp(f, 7000, 1), circular=True)
    return music_reverb(rng, mix, sr, 4.0, 0.2)


@reg("music/tension_loop.wav", "music", SR_MUS)
def tension_loop(rng):
    sr = SR_MUS
    bpm = 96.0
    beat = 60.0 / bpm
    bars = 24
    L = bars * 4 * beat
    n = ns(L, sr)
    tt = tv(n, sr)
    perc = Track(L, sr, tail=4)
    for bar in range(bars):
        inten = 0.55 + 0.45 * min(1.0, bar / 12)
        for bt in (0, 2):
            T = (bar * 4 + bt) * beat
            perc.put(T, thump(rng, sr, 80, 40, 0.16, 0.25), inten, 0.0)
            perc.put(T + 0.2, thump(rng, sr, 95, 50, 0.11, 0.2), 0.6 * inten, 0.0)
        if bar >= 8:
            for s in range(16):
                m = ns(0.03, sr)
                tick = hp(rng.standard_normal(m) * np.exp(-tv(m, sr) / 0.003), 4000, sr)
                perc.put((bar * 4 + s / 4) * beat, tick, (0.12 if s % 4 else 0.2) * (0.6 + 0.4 * rng.random()),
                         0.4 if s % 2 else -0.4)
        if bar % 4 == 0:
            clang = metal_swell(rng, hz("E3") * rng.uniform(0.98, 1.02), 0.05, sr, 0.003, 3.5)
            perc.put(bar * 4 * beat, clang, 0.25)
    # pulsing bass on 8ths
    e8 = beat / 2
    ph = np.mod(tt, e8) / e8
    pulse_env = np.exp(-ph * 4.0) * (1 - np.exp(-ph * e8 / 0.004))
    f_e1 = round(hz("E1") * L) / L
    f_e2 = round(hz("E2") * L) / L
    bass = np.sin(TAU * f_e1 * tt) + 0.6 * wt_play(wavetable(1.0 / np.arange(1, 16)), f_e2 * tt)
    bass = sfilt(bass, sr, lambda f: m_lp(f, 260, 2), circular=True) * (0.35 + 0.65 * pulse_env)
    strings = Track(L, sr, tail=6)
    clusters = [(0, ["E3", "F3", "Bb3"]), (8, ["B2", "C3", "F3"]), (16, ["E3", "F3", "B3", "C4"])]
    for bar0, notes in clusters:
        T = bar0 * 4 * beat
        for nt in notes:
            strings.put(T, pad_note(rng, hz(nt), 8 * 4 * beat - 1.0, sr, att=8.0, rel=2.5, bright=0.45, voices=3, det=9), 0.5)
    st = strings.looped()
    st *= (0.8 + 0.2 * np.sin(TAU * (round(6.4 * L) / L) * tt))[None, :]
    n2 = perc.n
    dr = drone_loop(rng, n2, sr, [hz("E2"), hz("Bb2")], nh=20, bright_hz=0.06, amp_hz=0.1, det=9)
    p = music_reverb(rng, perc.looped(), sr, 2.2, 0.25)
    s = music_reverb(rng, st, sr, 3.5, 0.45)
    mix = 0.75 * nrms(p) + 0.45 * nrms(bass)[None, :] * np.array([[1.0], [1.0]]) + 0.35 * nrms(s) + 0.25 * nrms(dr)
    return mix


@reg("music/death_sting.wav", "sting", SR_MUS)
def death_sting(rng):
    sr = SR_MUS
    n = ns(11.0, sr)
    out = np.zeros((2, n))
    m = ns(3.0, sr)
    t = tv(m, sr)
    boom = np.sin(TAU * np.cumsum(33 + 45 * np.exp(-t / 0.08)) / sr) * env_ad(m, sr, 0.004, 0.9)
    boom += 0.4 * lp(rng.standard_normal(m), 200, sr) * env_ad(m, sr, 0.003, 0.3)
    add(out, 0, norm(boom), pan(0) * 1.0)
    for nt, v in (("D2", 0.9), ("Eb2", 0.8), ("A2", 0.75), ("D3", 0.6), ("Ab3", 0.5)):
        add(out, ns(0.01, sr), piano(nt, v), pan(-0.2) * 0.35)
    add(out, ns(0.0, sr), metal_swell(rng, hz("Eb3"), 0.05, sr, 0.004, 5.0) * 0.12)
    for nt in ("D3", "F3", "A3", "Bb2"):
        add(out, ns(0.6, sr), pad_note(rng, hz(nt), 4.8, sr, att=1.5, rel=4.0, bright=0.2, voices=3, det=8) * 0.35)
    m = ns(8.0, sr)
    t = tv(m, sr)
    f = hz("E6") * 2 ** (-np.clip(t / 6.5, 0, 1) / 12)
    whine = np.sin(TAU * np.cumsum(f) / sr) * env_pts(m, sr, [(0, 0), (1.5, 1), (6, .6), (8, 0)])
    add(out, ns(0.5, sr), whine, pan(0.3) * 0.04)
    add(out, ns(3.6, sr), piano("A4", 0.4), pan(0.25) * 0.5)
    add(out, ns(5.6, sr), piano("D4", 0.3), pan(-0.1) * 0.45)
    out = music_reverb(rng, out, sr, 4.0, 0.5, circular=False)
    return fades(out, sr, 0.0, 2.0)


# =============================================================================
# Driver
# =============================================================================

LOOP_KINDS = ("loop", "music")


def render(rel, kind, sr, fn):
    name = Path(rel).stem
    rng = rng_for(name)
    res = fn(rng)
    opts = {}
    if isinstance(res, tuple):
        res, opts = res
    if kind in LOOP_KINDS:
        x = finish_loop(res, sr, peak_db=-6.0, rms_db=-20.0)
    elif kind == "sting":
        x = finish_oneshot(res, sr, peak_db=-6.0, fin=0.0, fout=0.2, trim_db=-60, lead_trim=False)
    else:
        x = finish_oneshot(res, sr, peak_db=-1.0, limit=opts.get("limit", 0.0), trim_db=opts.get("trim_db", -60.0))
    write_wav(OUT / rel, x, sr, zlib.crc32(rel.encode()) ^ 0x5EED)


def sfx_id(stem: str) -> str:
    return re.sub(r"_\d+$", "", stem)


def build_manifest():
    man = {"sfx": {}, "ambient": {}, "music": {}}
    for rel, kind, sr, fn in REGISTRY:
        folder, fname = rel.split("/")
        stem = Path(fname).stem
        if folder == "sfx":
            man["sfx"].setdefault(sfx_id(stem), []).append(rel)
        elif folder == "ambient":
            man["ambient"][re.sub(r"_loop$", "", stem)] = rel
        else:
            man["music"][stem] = rel
    for k in man["sfx"]:
        man["sfx"][k].sort(key=lambda r: [int(s) if s.isdigit() else s for s in re.split(r"(\d+)", r)])
    return man


def verify(man) -> bool:
    ok = True
    rows = []
    kinds = {rel: kind for rel, kind, _, _ in REGISTRY}
    files = [r for v in man["sfx"].values() for r in v] + list(man["ambient"].values()) + list(man["music"].values())
    total = 0
    for rel in files:
        p = OUT / rel
        if not p.exists():
            print(f"MISSING {rel}")
            ok = False
            continue
        total += p.stat().st_size
        x, sr = read_wav(p)
        ch, n = x.shape
        dur = n / sr
        pk = 20 * math.log10(max(np.max(np.abs(x)), 1e-9))
        r = 20 * math.log10(max(math.sqrt(np.mean(x ** 2)), 1e-9))
        clip = int(np.sum(np.abs(x) >= 0.99997))
        note = ""
        kind = kinds.get(rel, "?")
        if kind in LOOP_KINDS:
            d = np.abs(np.diff(x, axis=1))
            typ = float(np.median(d)) + 1e-6
            seam = float(np.max(np.abs(x[:, 0] - x[:, -1])))
            ratio = seam / typ
            p99 = float(np.percentile(d, 99.5))
            note = f"seam={seam:.5f} (step p50={typ:.5f} p99.5={p99:.5f})"
            if seam > max(p99, 0.002):
                note += " SEAM-WARN"
                ok = False
        else:
            edge = max(abs(x[:, 0]).max(), abs(x[:, -1]).max())
            note = f"edges={edge:.5f}"
        bad = (not np.all(np.isfinite(x))) or clip > 0 or dur < 0.03 or dur > 130
        if bad:
            ok = False
        rows.append((rel, sr, ch, dur, pk, r, clip, note, bad))
    for rel, sr, ch, dur, pk, r, clip, note, bad in rows:
        print(f"{'!!' if bad else '  '} {rel:40s} {sr:5d}Hz {ch}ch {dur:6.2f}s peak {pk:6.2f} dBFS  rms {r:6.1f}  clip={clip} {note}")
    print(f"\n{len(rows)} files, {total / 1e6:.2f} MB total, verify {'OK' if ok else 'FAILED'}")
    return ok


def extension_ids(man: dict) -> dict:
    """Keeps the ids of the companion generator gen_audio_br.py (v0.9 Brazilian regions) in
    audio.json when this script rewrites it; that script renders its own files."""
    sys.modules.setdefault("gen_audio", sys.modules[__name__])
    try:
        import gen_audio_br
    except ImportError:
        return man
    return gen_audio_br.add_ids(man)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--only", nargs="*", help="render only names containing any of these substrings")
    ap.add_argument("--verify", action="store_true", help="only verify existing files")
    args = ap.parse_args()
    if not args.verify:
        for rel, kind, sr, fn in REGISTRY:
            if args.only and not any(s in rel for s in args.only):
                continue
            t0 = time.time()
            render(rel, kind, sr, fn)
            print(f"rendered {rel} ({time.time() - t0:.1f}s)", flush=True)
    man = extension_ids(build_manifest())
    if not args.only:
        (OUT / "audio.json").write_text(json.dumps(man, indent=2) + "\n", encoding="utf-8")
        ok = verify(man)
        sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
