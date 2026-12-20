#!/usr/bin/env python3
"""Offline generator for every sound in ECHOES OF THE IMPOSSIBLE.

All music, ambience and sound effects are synthesised from scratch here (additive
pads, modal/FM bells, filtered noise, procedural reverb). Nothing is sampled.
Output: OGG Vorbis files in assets/audio/{music,sfx}/ that the Audio autoload loads.

Requirements: Python 3.9+, numpy, ffmpeg with libvorbis on PATH.
    python3 tools/audio/generate_audio.py            # everything
    python3 tools/audio/generate_audio.py sfx        # only one category
    python3 tools/audio/generate_audio.py music:gardens sfx:bell

Music and ambience loops are seamless: note tails and reverb wrap around the loop
point (circular convolution), so the Godot loop has no click or gap.
Every asset uses a fixed seed, so re-running produces identical files.
"""
from __future__ import annotations

import math
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

SR = 44100
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MUSIC_DIR = os.path.join(ROOT, "assets", "audio", "music")
SFX_DIR = os.path.join(ROOT, "assets", "audio", "sfx")
TAU = 2.0 * math.pi


# ============================================================================ basics

def midi_hz(m: float) -> float:
    return 440.0 * 2.0 ** ((m - 69.0) / 12.0)


def tarr(n: int, sr: int = SR) -> np.ndarray:
    return np.arange(n, dtype=np.float64) / sr


def db(x: float) -> float:
    return 10.0 ** (x / 20.0)


def smoothstep(x: np.ndarray) -> np.ndarray:
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def env_ar(n: int, attack: float, release: float, hold: float | None = None, sr: int = SR) -> np.ndarray:
    """Smooth attack, flat hold, cosine release. hold=None -> release starts at the end - release."""
    t = tarr(n, sr)
    total = n / sr
    if hold is None:
        hold = max(total - attack - release, 0.0)
    e = smoothstep(t / max(attack, 1e-4))
    rel_start = attack + hold
    r = np.clip((t - rel_start) / max(release, 1e-4), 0.0, 1.0)
    return e * (0.5 + 0.5 * np.cos(np.pi * r))


def env_perc(n: int, attack: float, decay: float, sr: int = SR) -> np.ndarray:
    t = tarr(n, sr)
    a = smoothstep(t / max(attack, 1e-4))
    return a * np.exp(-t / decay)


def pan_stereo(x: np.ndarray, pan: float) -> np.ndarray:
    """pan -1..1, equal power."""
    ang = (pan + 1.0) * math.pi / 4.0
    return np.stack([x * math.cos(ang), x * math.sin(ang)])


def add_at(buf: np.ndarray, start: int, sig: np.ndarray) -> None:
    """Add a (channels, n) signal into buf at sample offset, clipping at the end."""
    n = sig.shape[-1]
    end = min(start + n, buf.shape[-1])
    if end <= start:
        return
    buf[..., start:end] += sig[..., : end - start]


def add_wrap(buf: np.ndarray, start: int, sig: np.ndarray) -> None:
    """Circular add: anything past the end continues at the beginning (seamless loops)."""
    L = buf.shape[-1]
    n = sig.shape[-1]
    pos = start % L
    done = 0
    while done < n:
        chunk = min(n - done, L - pos)
        buf[..., pos : pos + chunk] += sig[..., done : done + chunk]
        done += chunk
        pos = 0


# ============================================================================ filters

def spectral_filter(x: np.ndarray, shape, sr: int = SR) -> np.ndarray:
    """Zero-phase filtering by a frequency response function (periodic: ideal for loops)."""
    n = x.shape[-1]
    f = np.fft.rfftfreq(n, 1.0 / sr)
    return np.fft.irfft(np.fft.rfft(x, axis=-1) * shape(f), n, axis=-1)


def lp_shape(fc: float, order: int = 2):
    return lambda f: 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order))


def hp_shape(fc: float, order: int = 2):
    return lambda f: 1.0 / np.sqrt(1.0 + (fc / np.maximum(f, 1e-3)) ** (2 * order))


def bp_shape(lo: float, hi: float, order: int = 2):
    l, h = hp_shape(lo, order), lp_shape(hi, order)
    return lambda f: l(f) * h(f)


def peak_shape(fc: float, q: float):
    return lambda f: 1.0 / (1.0 + ((f - fc) / (fc / q)) ** 2)


def svf_sweep(x: np.ndarray, cutoff: np.ndarray, q: float = 0.7, mode: str = "bp", sr: int = SR) -> np.ndarray:
    """Time-varying state-variable filter (per sample; used for short whooshes only)."""
    y = np.zeros_like(x)
    low = band = 0.0
    damp = 1.0 / q
    fc = np.clip(cutoff, 20.0, sr * 0.2)
    coef = 2.0 * np.sin(np.pi * fc / sr)
    xs = x.tolist()
    cs = coef.tolist()
    out = [0.0] * len(xs)
    for i in range(len(xs)):
        f = cs[i]
        high = xs[i] - low - damp * band
        band += f * high
        low += f * band
        out[i] = band if mode == "bp" else (low if mode == "lp" else high)
    y[:] = out
    return y


# ============================================================================ reverb

def make_ir(rng, seconds: float, decay: float, bright: float = 0.5, predelay: float = 0.018,
            stereo: bool = True, sr: int = SR) -> np.ndarray:
    """Synthetic hall: decorrelated noise with frequency-dependent exponential decay."""
    n = int(seconds * sr)
    t = tarr(n, sr)
    chans = []
    for _c in range(2 if stereo else 1):
        acc = np.zeros(n)
        # bands decay at different rates: lows ring longer than highs
        bands = [(20, 500, 1.15), (500, 2500, 0.85), (2500, 9000, 0.5 * (0.5 + bright)), (9000, 18000, 0.25 * bright)]
        for lo, hi, k in bands:
            nz = spectral_filter(rng.standard_normal(n), bp_shape(lo, hi, 3), sr)
            acc += nz * np.exp(-t * 6.91 / (decay * k))
        # soft onset (diffusion build-up)
        acc *= smoothstep(t / 0.06)
        pd = int(predelay * sr)
        acc = np.concatenate([np.zeros(pd), acc[: n - pd]])
        chans.append(acc / np.sqrt(np.sum(acc ** 2)))
    return np.stack(chans)


def reverb_circular(x: np.ndarray, ir: np.ndarray, wet: float) -> np.ndarray:
    """Loop-safe reverb: circular convolution over the loop length."""
    L = x.shape[-1]
    out = np.empty_like(x)
    for c in range(x.shape[0]):
        h = np.zeros(L)
        k = ir[c % ir.shape[0]]
        h[: min(L, k.size)] = k[:L]
        out[c] = np.fft.irfft(np.fft.rfft(x[c]) * np.fft.rfft(h), L)
    return x * (1.0 - wet * 0.5) + out * wet * 3.0


def reverb_tail(x: np.ndarray, ir: np.ndarray, wet: float) -> np.ndarray:
    """One-shot reverb: linear convolution, output grows by the IR length."""
    if x.ndim == 1:
        x = x[None, :]
    n = x.shape[-1] + ir.shape[-1]
    chans = max(x.shape[0], ir.shape[0])
    out = np.zeros((chans, n))
    nfft = 1 << (n - 1).bit_length()
    for c in range(chans):
        xc = x[c % x.shape[0]]
        h = ir[c % ir.shape[0]]
        wetc = np.fft.irfft(np.fft.rfft(xc, nfft) * np.fft.rfft(h, nfft), nfft)[:n]
        out[c, : xc.size] += xc * (1.0 - wet * 0.5)
        out[c] += wetc * wet * 3.0
    return out


# ============================================================================ instruments

def pad_note(f: float, dur: float, rng, attack: float = 2.2, release: float = 3.0,
             harmonics: int = 7, tilt: float = 1.7, detune_c: float = 7.0, formant=None) -> np.ndarray:
    """Warm additive pad: three detuned voices spread in stereo, slow swell."""
    n = int((dur + release) * SR)
    t = tarr(n)
    env = env_ar(n, attack, release, hold=max(dur - attack, 0.0))
    out = np.zeros((2, n))
    for vi, det in enumerate((-detune_c, 0.0, detune_c)):
        fr = f * 2.0 ** (det / 1200.0)
        v = np.zeros(n)
        for h in range(1, harmonics + 1):
            fh = fr * h
            if fh > 7000:
                break
            amp = 1.0 / h ** tilt
            if formant is not None:
                amp *= formant(fh)
            ph = rng.uniform(0, TAU)
            # very slow drift on each partial keeps the pad alive
            drift = 0.0009 * np.sin(TAU * (0.07 + 0.05 * rng.random()) * t + ph)
            v += amp * np.sin(TAU * fh * t * (1.0 + drift) + ph)
        out += pan_stereo(v, (-0.65, 0.0, 0.65)[vi])
    return out * env / 3.0


def vowel_ah(f: np.ndarray | float) -> float:
    return 0.15 + math.exp(-((f - 720) / 160) ** 2) + 0.7 * math.exp(-((f - 1150) / 190) ** 2) + 0.3 * math.exp(-((f - 2600) / 260) ** 2)


def modal_note(f: float, ratios, amps, decays, length: float, attack: float = 0.002,
               click: float = 0.0, rng=None) -> np.ndarray:
    """Struck object: sum of exponentially decaying partials (marimba, kalimba, bells)."""
    n = int(length * SR)
    t = tarr(n)
    pitch_k = (440.0 / f) ** 0.35
    v = np.zeros(n)
    for r, a, d in zip(ratios, amps, decays):
        fr = f * r
        if fr > 16000:
            continue
        v += a * np.sin(TAU * fr * t) * np.exp(-t / (d * pitch_k))
    v *= smoothstep(t / attack)
    if click > 0 and rng is not None:
        cn = int(0.006 * SR)
        nz = spectral_filter(rng.standard_normal(cn), bp_shape(f * 2, min(f * 12, 15000)))
        v[:cn] += click * nz * np.exp(-np.arange(cn) / (0.0015 * SR))
    return v


def marimba(f, length=2.2, rng=None):
    return modal_note(f, [1.0, 3.93, 9.2], [1.0, 0.32, 0.08], [0.75, 0.22, 0.06], length, 0.003, 0.25, rng)


def kalimba(f, length=2.4, rng=None):
    return modal_note(f, [1.0, 5.4, 12.6, 2.0], [1.0, 0.22, 0.07, 0.12], [1.3, 0.16, 0.05, 0.4], length, 0.002, 0.35, rng)


def glass(f, length=3.0, index=1.6, ratio=3.5, decay=1.4) -> np.ndarray:
    """FM glass bell: inharmonic sparkle that settles into a pure tone."""
    n = int(length * SR)
    t = tarr(n)
    idx = index * np.exp(-t / 0.35)
    v = np.sin(TAU * f * t + idx * np.sin(TAU * f * ratio * t))
    v += 0.25 * np.sin(TAU * f * 2.0 * t) * np.exp(-t / (decay * 0.4))
    return v * env_perc(n, 0.003, decay)


def big_bell(f, length=5.0) -> np.ndarray:
    """Hand-tuned partial set of a cast bell (hum, prime, tierce, quint, nominal...)."""
    ratios = [0.5, 1.0, 1.183, 1.506, 2.0, 2.514, 2.662, 3.011, 4.166]
    amps = [0.55, 1.0, 0.6, 0.35, 0.8, 0.35, 0.25, 0.2, 0.12]
    decays = [3.2, 2.4, 1.8, 1.4, 1.3, 0.9, 0.8, 0.6, 0.35]
    n = int(length * SR)
    t = tarr(n)
    v = np.zeros(n)
    for r, a, d in zip(ratios, amps, decays):
        beat = 1.0 + 0.04 * np.sin(TAU * (0.8 + r * 0.3) * t)
        v += a * beat * np.sin(TAU * f * r * t) * np.exp(-t / d)
    return v * smoothstep(t / 0.002)


def soft_bass(f, dur, release=2.0) -> np.ndarray:
    n = int((dur + release) * SR)
    t = tarr(n)
    v = np.sin(TAU * f * t) + 0.18 * np.sin(TAU * 2 * f * t) + 0.05 * np.sin(TAU * 3 * f * t)
    return v * env_ar(n, 1.2, release, hold=max(dur - 1.2, 0.0))


# ============================================================================ music

WORLDS = {
    # key: root midi, bpm, bars per chord, chords (semitones from root), scale, instrument recipe
    "menu": dict(root=62, bpm=58, bars=2, seed=11,
                 chords=[[0, 4, 7, 11, 14], [5, 9, 12, 16, 19], [-3, 0, 4, 7, 11], [-5, -1, 0, 2, 7]],
                 scale=[0, 2, 4, 6, 7, 9, 11], arp="glass", arp_density=0.28, arp_oct=1,
                 melody="glass", mel_density=0.18, pad_tilt=1.9, reverb=(5.5, 0.55), bass=True),
    "foundations": dict(root=60, bpm=76, bars=2, seed=21,
                        chords=[[0, 4, 7, 14], [-3, 0, 4, 7, 11], [5, 9, 12, 16], [7, 11, 14, 19]],
                        scale=[0, 2, 4, 7, 9], arp="marimba", arp_density=0.55, arp_oct=0,
                        melody="glass", mel_density=0.16, pad_tilt=1.7, reverb=(4.0, 0.42), bass=True),
    "hollow_sky": dict(root=64, bpm=66, bars=2, seed=31,
                       chords=[[0, 4, 7, 11, 18], [2, 6, 9, 14, 18], [-3, 0, 4, 7, 11], [5, 9, 12, 16, 21]],
                       scale=[0, 2, 4, 6, 7, 9, 11], arp="glass_hi", arp_density=0.36, arp_oct=1,
                       melody="glass", mel_density=0.14, pad_tilt=2.1, reverb=(7.0, 0.6), bass=False),
    "gardens": dict(root=57, bpm=84, bars=2, seed=41,
                    chords=[[0, 3, 7, 10, 14], [5, 9, 12, 15, 19], [-4, 0, 3, 7, 12], [-2, 2, 5, 7, 14]],
                    scale=[0, 2, 3, 5, 7, 9, 10], arp="kalimba", arp_density=0.6, arp_oct=1,
                    melody="marimba", mel_density=0.2, pad_tilt=1.6, reverb=(3.6, 0.4), bass=True),
    "horizon": dict(root=54, bpm=70, bars=2, seed=51,
                    chords=[[0, 3, 7, 10, 14], [-4, 0, 3, 7, 11], [3, 7, 10, 15, 19], [-2, 3, 5, 10], [-2, 2, 5, 9]],
                    scale=[0, 2, 3, 5, 7, 9, 10], arp="glass", arp_density=0.42, arp_oct=1,
                    melody="choir_bell", mel_density=0.22, pad_tilt=1.5, reverb=(6.5, 0.55), bass=True, choir=True),
}


def _arp_voice(kind: str, f: float, rng) -> np.ndarray:
    if kind == "marimba":
        return marimba(f, 2.0, rng)
    if kind == "kalimba":
        return kalimba(f, 2.4, rng)
    if kind == "glass_hi":
        return glass(f, 3.2, 1.2, 3.5, 1.6)
    if kind == "choir_bell":
        return 0.6 * glass(f, 3.5, 0.9, 2.0, 2.0) + 0.4 * marimba(f, 3.5, rng)[: int(3.5 * SR)]
    return glass(f, 3.0, 1.5, 3.5, 1.3)


def compose(key: str) -> np.ndarray:
    cfg = WORLDS[key]
    rng = np.random.default_rng(cfg["seed"])
    beat = 60.0 / cfg["bpm"]
    bar = beat * 4
    chord_len = bar * cfg["bars"]
    chords = cfg["chords"]
    # Two passes through the progression; the second varies arp and melody.
    seq = chords + chords
    L = int(round(len(seq) * chord_len * SR))
    tail = int(9.0 * SR)
    buf = np.zeros((2, L + tail))
    root = cfg["root"]

    # --- pad (and choir) ---------------------------------------------------
    for ci, ch in enumerate(seq):
        t0 = int(ci * chord_len * SR)
        for k, semi in enumerate(ch):
            f = midi_hz(root - 12 + semi if k < 2 else root + semi - 12 * (semi > 14))
            p = pad_note(f, chord_len + 0.4, rng, attack=min(2.4, chord_len * 0.4), release=3.2,
                         tilt=cfg["pad_tilt"])
            add_at(buf, t0, p * 0.13)
            if cfg.get("choir") and k in (1, 2, 3):
                c = pad_note(midi_hz(root + semi), chord_len + 0.4, rng, attack=2.8, release=3.5,
                             harmonics=14, tilt=0.9, detune_c=11.0, formant=vowel_ah)
                add_at(buf, t0, c * 0.09 * (0.6 + 0.4 * (ci >= len(chords))))
        if cfg.get("bass"):
            b = soft_bass(midi_hz(root - 24 + (ch[0] % 12 if ch[0] >= 0 else ch[0] + 12)), chord_len)
            add_at(buf, t0, pan_stereo(b, 0.0) * 0.14)

    # --- arpeggio: a one-bar rhythmic motif mapped onto each chord ----------
    steps = 8  # eighth notes
    motif = [(s, rng.integers(0, 5)) for s in range(steps) if rng.random() < cfg["arp_density"]]
    if not motif:
        motif = [(0, 0), (4, 2)]
    for ci, ch in enumerate(seq):
        tones = sorted(set([c % 12 for c in ch]))
        second = ci >= len(chords)
        for b in range(cfg["bars"]):
            for s, idx in motif:
                if second and rng.random() < 0.25:
                    continue  # breathe
                if not second and b == cfg["bars"] - 1 and s >= 6:
                    continue
                tone = tones[(idx + b + (1 if second else 0)) % len(tones)]
                octave = 12 * (cfg["arp_oct"] + (1 if idx >= 4 else 0))
                f = midi_hz(root + tone + octave)
                v = _arp_voice(cfg["arp"], f, rng)
                vel = 0.75 + 0.25 * (s % 4 == 0) - 0.1 * rng.random()
                ts = ci * chord_len + b * bar + s * beat / 2 + rng.normal(0, 0.006)
                add_at(buf, int(ts * SR), pan_stereo(v, rng.uniform(-0.5, 0.5)) * 0.17 * vel)

    # --- melody: sparse phrases on the beat, chord tones with stepwise passing tones
    scale = cfg["scale"]
    deg = 2
    for ci, ch in enumerate(seq):
        if ci % 2 == 1 and rng.random() < 0.5:
            continue
        tones = [c % 12 for c in ch]
        for bt in range(int(cfg["bars"] * 4)):
            if rng.random() > cfg["mel_density"] * (1.4 if ci >= len(chords) else 1.0):
                continue
            deg = int(np.clip(deg + rng.choice([-2, -1, 1, 1, 2]), 0, len(scale) * 2 - 1))
            semi = scale[deg % len(scale)] + 12 * (deg // len(scale))
            if semi % 12 not in tones and rng.random() < 0.6:
                semi = min(tones, key=lambda x: abs((x % 12) - semi % 12)) + 12 * (semi // 12)
            f = midi_hz(root + 12 + semi)
            v = _arp_voice(cfg["melody"], f, rng)
            ts = ci * chord_len + bt * beat
            add_at(buf, int(ts * SR), pan_stereo(v, rng.uniform(-0.3, 0.3)) * 0.17)

    # wrap the tail into the beginning, then loop-safe reverb
    buf[:, :tail] += buf[:, L : L + tail]
    buf = buf[:, :L]
    rv_len, wet = cfg["reverb"]
    ir = make_ir(rng, min(rv_len, L / SR * 0.5), rv_len * 0.8, bright=0.45)
    out = reverb_circular(buf, ir, wet)
    out = spectral_filter(out, lambda f: hp_shape(35, 2)(f) * lp_shape(11000, 1)(f))
    return master(out, rms_db=-21.0, peak_db=-1.5)


# ============================================================================ ambience

def periodic_lfo(L: int, rng, max_k: int = 6, terms: int = 4) -> np.ndarray:
    """Smooth random curve 0..1 that is exactly periodic over L samples."""
    t = np.arange(L) / L
    v = np.zeros(L)
    for _ in range(terms):
        k = int(rng.integers(1, max_k + 1))
        v += rng.uniform(0.4, 1.0) * np.sin(TAU * k * t + rng.uniform(0, TAU))
    v -= v.min()
    return v / max(v.max(), 1e-9)


def noise_band(L, rng, shape) -> np.ndarray:
    x = spectral_filter(rng.standard_normal((2, L)), shape)
    return x / np.std(x)


def ambience(key: str) -> np.ndarray:
    seeds = {"foundations": 101, "hollow_sky": 202, "gardens": 303, "horizon": 404}
    rng = np.random.default_rng(seeds[key])
    L = int(32.0 * SR)
    t = np.arange(L) / SR
    out = np.zeros((2, L))
    if key == "foundations":
        out += noise_band(L, rng, bp_shape(60, 380, 2)) * (0.25 + 0.75 * periodic_lfo(L, rng, 5)) * 0.5
        out += noise_band(L, rng, bp_shape(500, 1400, 2)) * periodic_lfo(L, rng, 7) ** 2 * 0.12
        hum = np.sin(TAU * 55.0 * t) + 0.6 * np.sin(TAU * 55.0 * 1.5 * t) + 0.3 * np.sin(TAU * 110.25 * t)
        out += pan_stereo(hum * (0.4 + 0.6 * periodic_lfo(L, rng, 3)), 0.0) * 0.05
        for _ in range(7):  # distant stone resonances
            f = float(rng.choice([196.0, 220.0, 293.66, 329.63]))
            v = modal_note(f, [1.0, 2.76, 5.4], [1.0, 0.4, 0.15], [1.2, 0.5, 0.2], 3.0, 0.004)
            add_wrap(out, int(rng.integers(0, L)), pan_stereo(v, rng.uniform(-0.8, 0.8)) * 0.05)
        wet = 0.5
    elif key == "hollow_sky":
        g = periodic_lfo(L, rng, 6)
        out += noise_band(L, rng, bp_shape(120, 900, 2)) * (0.3 + 0.7 * g) * 0.38
        out += noise_band(L, rng, bp_shape(1800, 5000, 2)) * g ** 3 * 0.1
        for fc in (740.0, 990.0, 1320.0):  # whistling gaps between the islands
            w = noise_band(L, rng, peak_shape(fc, 40.0))
            out += w * periodic_lfo(L, rng, 4) ** 4 * 0.06
        for _ in range(9):  # far wind chimes
            f = midi_hz(float(rng.choice([76, 78, 80, 83, 85, 88])))
            add_wrap(out, int(rng.integers(0, L)), pan_stereo(glass(f, 3.0, 1.0, 3.5, 1.4), rng.uniform(-0.9, 0.9)) * 0.03)
        wet = 0.6
    elif key == "gardens":
        out += noise_band(L, rng, bp_shape(150, 1200, 2)) * (0.3 + 0.7 * periodic_lfo(L, rng, 5)) * 0.22
        rustle = noise_band(L, rng, bp_shape(2500, 7500, 2))
        grain = periodic_lfo(L, rng, 60, 10) ** 6
        out += rustle * grain * 0.1
        for _ in range(14):  # birds: short pitch-swept trills
            start = int(rng.integers(0, L))
            f0 = rng.uniform(2600, 4200)
            notes = int(rng.integers(2, 6))
            for k in range(notes):
                n = int(rng.uniform(0.05, 0.11) * SR)
                tt = tarr(n)
                sweep = f0 * (1.0 + rng.uniform(0.1, 0.35) * np.sin(np.pi * tt / tt[-1]))
                ph = TAU * np.cumsum(sweep) / SR
                v = np.sin(ph) * np.sin(np.pi * tt / tt[-1]) ** 2
                add_wrap(out, start + k * int(0.13 * SR), pan_stereo(v, rng.uniform(-0.9, 0.9)) * 0.035)
        for _ in range(16):  # water drips
            n = int(0.09 * SR)
            tt = tarr(n)
            f = rng.uniform(700, 1300)
            ph = TAU * np.cumsum(f * (1 + 1.2 * tt / tt[-1])) / SR
            v = np.sin(ph) * np.exp(-tt / 0.02)
            add_wrap(out, int(rng.integers(0, L)), pan_stereo(v, rng.uniform(-0.7, 0.7)) * 0.05)
        wet = 0.4
    else:  # horizon
        out += noise_band(L, rng, bp_shape(80, 600, 2)) * (0.3 + 0.7 * periodic_lfo(L, rng, 4)) * 0.3
        drone = np.zeros(L)
        for f, a in ((46.25, 1.0), (69.3, 0.6), (92.5, 0.45), (138.6, 0.2)):
            drone += a * np.sin(TAU * f * t + rng.uniform(0, TAU))
        out += pan_stereo(drone * (0.5 + 0.5 * periodic_lfo(L, rng, 3)), 0.0) * 0.05
        for f in (1480.0, 1864.7, 2217.5, 2793.8):  # shimmering high partials
            trem = periodic_lfo(L, rng, 9) ** 3
            out += pan_stereo(np.sin(TAU * f * t) * trem, rng.uniform(-0.7, 0.7)) * 0.012
        wet = 0.55
    ir = make_ir(rng, 4.0, 3.5, bright=0.4)
    out = reverb_circular(out, ir, wet)
    out = spectral_filter(out, hp_shape(30, 2))
    return master(out, rms_db=-27.0, peak_db=-4.0)


# ============================================================================ sfx

def noise(n, rng):
    return rng.standard_normal(n)


def sfx_step(rng, variant: int) -> np.ndarray:
    n = int(0.16 * SR)
    t = tarr(n)
    lo, hi = [(350, 2400), (300, 2000), (420, 2800), (380, 2200)][variant]
    grit = spectral_filter(noise(n, rng), bp_shape(lo, hi, 2)) * np.exp(-t / 0.018)
    f0 = [128.0, 116.0, 138.0, 122.0][variant]
    thump = np.sin(TAU * f0 * t * (1 - 0.25 * t)) * env_perc(n, 0.002, 0.03)
    v = 0.6 * grit / np.max(np.abs(grit)) + 0.7 * thump
    return v


def sfx_tap(rng):
    n = int(0.35 * SR)
    t = tarr(n)
    return (np.sin(TAU * 1318.5 * t) + 0.25 * np.sin(TAU * 2637 * t)) * env_perc(n, 0.002, 0.07)


def sfx_deny(rng):
    out = np.zeros(int(0.4 * SR))
    for k, f in enumerate((311.1, 261.6)):
        n = int(0.16 * SR)
        t = tarr(n)
        v = (np.sin(TAU * f * t) + 0.3 * np.sin(TAU * 3 * f * t)) * env_ar(n, 0.01, 0.1)
        out[int(k * 0.12 * SR) : int(k * 0.12 * SR) + n] += v
    return spectral_filter(out, lp_shape(1800, 2))


def sfx_grab(rng):
    n = int(0.3 * SR)
    t = tarr(n)
    click = spectral_filter(noise(n, rng), hp_shape(2500, 2)) * np.exp(-t / 0.004)
    thump = np.sin(TAU * 180 * t) * env_perc(n, 0.002, 0.05)
    rise = np.sin(TAU * (600 + 500 * t) * t) * env_perc(n, 0.01, 0.06) * 0.3
    return 0.35 * click + thump + rise


def sfx_tick(rng):
    n = int(0.12 * SR)
    v = modal_note(880.0, [1.0, 2.71, 4.9], [1.0, 0.5, 0.2], [0.03, 0.015, 0.008], 0.12, 0.0008, 0.6, rng)
    return v


def sfx_snap(rng):
    n = int(0.7 * SR)
    t = tarr(n)
    thunk = np.sin(TAU * 92 * t * (1 - 0.3 * t)) * env_perc(n, 0.002, 0.09)
    ring = modal_note(415.3, [1.0, 2.32, 3.88], [0.5, 0.25, 0.1], [0.28, 0.12, 0.06], 0.7, 0.002)
    grit = spectral_filter(noise(n, rng), bp_shape(400, 3000, 2)) * np.exp(-t / 0.03) * 0.15
    return thunk + ring + grit


def sfx_thunk(rng):
    n = int(0.9 * SR)
    t = tarr(n)
    f = 80 - 30 * (1 - np.exp(-t / 0.08))
    body = np.sin(TAU * np.cumsum(f) / SR) * env_perc(n, 0.003, 0.18)
    dust = spectral_filter(noise(n, rng), lp_shape(900, 2)) * np.exp(-t / 0.12) * 0.25
    return body + dust


def sfx_rumble(rng):
    n = int(1.5 * SR)
    t = tarr(n)
    low = spectral_filter(noise(n, rng), bp_shape(30, 200, 3))
    low /= np.max(np.abs(low))
    crackle = np.zeros(n)
    for _ in range(40):
        p = int(rng.integers(0, n - 400))
        crackle[p : p + 200] += rng.uniform(-1, 1) * np.exp(-np.arange(200) / 30.0)
    crackle = spectral_filter(crackle, bp_shape(300, 2500, 1))
    env = env_ar(n, 0.25, 0.7)
    return (low + 0.4 * crackle) * env


def sfx_living(rng):
    n = int(1.4 * SR)
    t = tarr(n)
    swell = svf_sweep(noise(n, rng) * 0.5, 300 + 2200 * smoothstep(t / 1.1), 1.4, "bp")
    creak_f = 150 + 30 * np.sin(TAU * 7 * t) + 80 * t
    creak = np.sin(TAU * np.cumsum(creak_f) / SR + 2.0 * np.sin(TAU * 3.1 * creak_f.mean() * t)) * 0.2
    rustle = spectral_filter(noise(n, rng), bp_shape(2500, 7000, 2))
    grains = (np.sin(TAU * 13 * t) * np.sin(TAU * 7.3 * t)) ** 4
    env = env_ar(n, 0.35, 0.6)
    bloom = glass(midi_hz(81), 1.4, 0.8, 2.0, 0.6) * 0.25
    v = (swell / max(np.max(np.abs(swell)), 1e-9) * 0.6 + creak * env + rustle * grains * 0.2) * env
    v[: bloom.size] += np.concatenate([np.zeros(int(0.45 * SR)), bloom])[: bloom.size]
    return v


def sfx_plate(rng):
    n = int(1.0 * SR)
    t = tarr(n)
    click = spectral_filter(noise(n, rng), hp_shape(1500, 2)) * np.exp(-t / 0.005) * 0.3
    dum = np.sin(TAU * 220 * t) * env_perc(n, 0.003, 0.12)
    chime = glass(659.25, 1.0, 0.8, 2.0, 0.5) * 0.4
    return click + dum + chime


def sfx_bell(rng):
    return big_bell(392.0, 4.5)


def sfx_reveal(rng):
    n = int(2.0 * SR)
    out = np.zeros(n)
    for k, m in enumerate((72, 74, 76, 79, 81, 84)):
        v = glass(midi_hz(m), 1.4, 1.2, 3.5, 0.7)
        s = int(k * 0.11 * SR)
        out[s : s + v.size] += v[: n - s] * (0.6 + 0.08 * k)
    t = tarr(n)
    shimmer = spectral_filter(noise(n, rng), bp_shape(5000, 12000, 2)) * smoothstep(t / 0.8) * np.exp(-np.maximum(t - 0.8, 0) / 0.4)
    return out + shimmer * 0.06


def sfx_fragment(rng):
    n = int(1.8 * SR)
    out = np.zeros(n)
    for k, m in enumerate((84, 88, 91, 98)):
        v = glass(midi_hz(m), 1.8, 1.6, 3.5, 0.9)
        s = int(k * 0.045 * SR)
        out[s : s + v.size] += v[: n - s] * (1.0 - 0.15 * k)
    t = tarr(n)
    sparkle = spectral_filter(noise(n, rng), bp_shape(7000, 15000, 2)) * np.exp(-t / 0.25) * 0.08
    return out + sparkle


def sfx_glyph(rng):
    n = int(3.0 * SR)
    t = tarr(n)
    swell = np.zeros(n)
    pre = glass(midi_hz(79), 0.6, 0.6, 2.0, 0.3)[::-1]
    swell[: pre.size] += pre * 0.5
    low = big_bell(196.0, 2.6) * 0.5
    swell[int(0.6 * SR) : int(0.6 * SR) + low.size] += low[: n - int(0.6 * SR)]
    for m, a in ((67, 0.4), (74, 0.3), (79, 0.25)):
        v = glass(midi_hz(m), 2.4, 0.8, 2.0, 1.2) * a
        swell[int(0.6 * SR) : int(0.6 * SR) + v.size] += v[: n - int(0.6 * SR)]
    trem = 0.75 + 0.25 * np.sin(TAU * 5.0 * t)
    return swell * trem


def sfx_gravity(rng):
    n = int(1.1 * SR)
    t = tarr(n)
    cut = 250 + 2600 * np.sin(np.pi * np.clip(t / 0.9, 0, 1)) ** 1.5
    whoosh = svf_sweep(noise(n, rng), cut, 2.5, "bp")
    whoosh /= max(np.max(np.abs(whoosh)), 1e-9)
    f = 140 + 320 * smoothstep(t / 0.5) - 120 * smoothstep((t - 0.5) / 0.5)
    tone = np.sin(TAU * np.cumsum(f) / SR + 1.5 * np.sin(TAU * 6 * t)) * 0.3
    return (whoosh * 0.8 + tone) * env_ar(n, 0.12, 0.35)


def sfx_gravity_move(rng):
    n = int(0.45 * SR)
    t = tarr(n)
    cut = 600 + 2800 * np.sin(np.pi * t / t[-1])
    w = svf_sweep(noise(n, rng), cut, 1.6, "bp")
    return w / max(np.max(np.abs(w)), 1e-9) * env_ar(n, 0.08, 0.2)


def sfx_echo_record(rng):
    n = int(1.3 * SR)
    out = np.zeros(n)
    g = glass(midi_hz(76), 0.8, 1.2, 3.5, 0.35)[::-1]  # reversed: swells in
    out[: g.size] += g
    for k in range(1, 4):  # trailing echoes
        d = int((0.8 + 0.12 * k) * SR) - g.size
        v = glass(midi_hz(76), 0.4, 0.8, 3.5, 0.15) * (0.5 ** k)
        s = int(0.8 * SR) + int(k * 0.12 * SR)
        out[s : s + v.size] += v[: max(n - s, 0)]
    return out


def sfx_echo_fade(rng):
    n = int(1.6 * SR)
    out = np.zeros(n)
    for k, m in enumerate((88, 84, 79, 76)):
        v = glass(midi_hz(m), 0.9, 0.7, 2.0, 0.4) * (0.8 ** k)
        s = int(k * 0.16 * SR)
        out[s : s + v.size] += v[: n - s]
    return out


def sfx_fall(rng):
    n = int(1.0 * SR)
    t = tarr(n)
    f = 900 * np.exp(-t * 1.8)
    whistle = np.sin(TAU * np.cumsum(f) / SR) * env_ar(n, 0.03, 0.4) * 0.4
    air = svf_sweep(noise(n, rng), 2500 * np.exp(-t * 2.0) + 200, 1.2, "bp")
    air /= max(np.max(np.abs(air)), 1e-9)
    return whistle + air * 0.5 * env_ar(n, 0.05, 0.5)


def sfx_appear(rng):
    n = int(1.4 * SR)
    out = np.zeros(n)
    for k, m in enumerate((79, 83, 86, 91)):
        v = glass(midi_hz(m), 1.2, 1.0, 2.0, 0.5) * 0.6
        s = int(k * 0.07 * SR)
        out[s : s + v.size] += v[: n - s]
    t = tarr(n)
    swell = spectral_filter(noise(n, rng), bp_shape(1500, 6000, 2)) * smoothstep(t / 0.3) * np.exp(-t / 0.35) * 0.12
    return out + swell


def sfx_complete(rng):
    n = int(4.5 * SR)
    out = np.zeros((2, n))
    for m in (48, 55, 64, 71, 74):  # Cmaj9 swell
        add_at(out, 0, pad_note(midi_hz(m), 2.2, rng, attack=0.5, release=2.0, tilt=1.6) * 0.35)
    for k, m in enumerate((72, 76, 79, 83, 86, 88)):
        v = glass(midi_hz(m), 2.8, 1.2, 3.5, 1.2)
        add_at(out, int((0.15 + k * 0.13) * SR), pan_stereo(v, -0.5 + k * 0.2) * 0.5)
    return out


def sfx_hint(rng):
    n = int(1.4 * SR)
    out = np.zeros(n)
    for k, m in enumerate((79, 86)):
        v = glass(midi_hz(m), 1.0, 0.6, 2.0, 0.45)
        s = int(k * 0.18 * SR)
        out[s : s + v.size] += v[: n - s]
    return out


def sfx_camera(rng):
    n = int(0.7 * SR)
    t = tarr(n)
    cut = 200 + 900 * np.sin(np.pi * t / t[-1])
    w = svf_sweep(noise(n, rng), cut, 1.2, "bp")
    return w / max(np.max(np.abs(w)), 1e-9) * env_ar(n, 0.15, 0.3)


def sfx_ui(rng):
    n = int(0.25 * SR)
    t = tarr(n)
    return (np.sin(TAU * 880 * t) + 0.2 * np.sin(TAU * 1760 * t)) * env_perc(n, 0.002, 0.04)


def sfx_ui_back(rng):
    n = int(0.25 * SR)
    t = tarr(n)
    return (np.sin(TAU * 587.3 * t) + 0.2 * np.sin(TAU * 1174.7 * t)) * env_perc(n, 0.002, 0.045)


def sfx_note(rng):
    # Pure tone at C5; Audio.play_note() re-pitches it into a pentatonic phrase.
    n = int(1.8 * SR)
    t = tarr(n)
    f = 523.25
    v = np.sin(TAU * f * t) + 0.18 * np.sin(TAU * 2 * f * t) * np.exp(-t / 0.4) + 0.06 * np.sin(TAU * 3 * f * t) * np.exp(-t / 0.2)
    return v * env_perc(n, 0.012, 0.55)


def sfx_discovery(rng):
    n = int(2.6 * SR)
    out = np.zeros(n)
    for k, m in enumerate((79, 84, 88, 91)):
        v = glass(midi_hz(m), 2.0, 1.4, 3.5, 1.0) * (0.7 + 0.1 * k)
        s = int(k * 0.09 * SR)
        out[s : s + v.size] += v[: n - s]
    return out


# name -> (function, peak dBFS, reverb wet)
SFX = {
    "tap": (sfx_tap, -9.0, 0.15), "deny": (sfx_deny, -8.0, 0.1), "grab": (sfx_grab, -7.0, 0.12),
    "tick": (sfx_tick, -9.0, 0.08), "snap": (sfx_snap, -4.0, 0.2), "thunk": (sfx_thunk, -3.0, 0.2),
    "rumble": (sfx_rumble, -4.0, 0.25), "living": (sfx_living, -5.0, 0.3), "plate": (sfx_plate, -5.0, 0.2),
    "bell": (sfx_bell, -3.0, 0.35), "reveal": (sfx_reveal, -5.0, 0.4), "fragment": (sfx_fragment, -4.0, 0.35),
    "glyph": (sfx_glyph, -3.0, 0.4), "gravity": (sfx_gravity, -5.0, 0.25),
    "gravity_move": (sfx_gravity_move, -9.0, 0.15), "echo_record": (sfx_echo_record, -5.0, 0.35),
    "echo_fade": (sfx_echo_fade, -7.0, 0.4), "fall": (sfx_fall, -5.0, 0.3), "appear": (sfx_appear, -6.0, 0.35),
    "complete": (sfx_complete, -2.0, 0.4), "hint": (sfx_hint, -7.0, 0.35), "camera": (sfx_camera, -9.0, 0.2),
    "ui": (sfx_ui, -10.0, 0.1), "ui_back": (sfx_ui_back, -11.0, 0.1), "note": (sfx_note, -6.0, 0.35),
    "discovery": (sfx_discovery, -4.0, 0.4),
}


def render_sfx(name: str) -> list[tuple[str, np.ndarray]]:
    rng = np.random.default_rng(abs(hash_name(name)))
    ir = make_ir(rng, 1.6, 1.3, bright=0.55)
    if name == "step":
        res = []
        for v in range(4):
            x = sfx_step(rng, v)
            x = trim_silence(reverb_tail(x, ir[:, : int(0.5 * SR)], 0.06), -60.0)
            res.append(("step" if v == 0 else "step_%d" % (v + 1), peak_norm(fade_end(x), -10.0)))
        return res
    fn, peak, wet = SFX[name]
    x = fn(rng)
    x = reverb_tail(x, ir, wet)
    return [(name, peak_norm(fade_end(trim_silence(x, -62.0)), peak))]


def hash_name(s: str) -> int:
    h = 2166136261
    for ch in s.encode():
        h = ((h ^ ch) * 16777619) & 0xFFFFFFFF
    return h


# ============================================================================ mastering / io

def master(x: np.ndarray, rms_db: float, peak_db: float) -> np.ndarray:
    x = x - np.mean(x, axis=-1, keepdims=True)
    rms = np.sqrt(np.mean(x ** 2))
    x = x * (db(rms_db) / max(rms, 1e-12))
    lim = db(peak_db)
    return np.tanh(x / lim) * lim  # gentle soft-clip only touches rare peaks


def peak_norm(x: np.ndarray, peak_db: float) -> np.ndarray:
    return x * (db(peak_db) / max(np.max(np.abs(x)), 1e-12))


def fade_end(x: np.ndarray, sec: float = 0.05) -> np.ndarray:
    """Fade the tail to silence, and ramp the first 1.5 ms in so no one-shot starts with a click."""
    n = min(int(sec * SR), x.shape[-1])
    x = x.copy()
    x[..., -n:] *= np.linspace(1.0, 0.0, n)
    a = min(int(0.0015 * SR), x.shape[-1])
    x[..., :a] *= np.linspace(0.0, 1.0, a)
    return x


def trim_silence(x: np.ndarray, thresh_db: float = -70.0) -> np.ndarray:
    a = np.max(np.abs(x), axis=0) if x.ndim > 1 else np.abs(x)
    th = np.max(a) * db(thresh_db)
    idx = np.nonzero(a > th)[0]
    end = int(idx[-1]) + int(0.02 * SR) if idx.size else a.size
    return x[..., :end]


def write_ogg(path: str, x: np.ndarray, quality: float) -> None:
    if x.ndim == 1:
        x = x[None, :]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").T.copy()
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        wav_path = tmp.name
    try:
        with wave.open(wav_path, "wb") as w:
            w.setnchannels(x.shape[0])
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav_path, "-c:a", "libvorbis",
                        "-q:a", str(quality), path], check=True)
    finally:
        os.unlink(wav_path)
    print("  %-42s %5.1fs  %6.1f KB" % (os.path.relpath(path, ROOT), x.shape[-1] / SR, os.path.getsize(path) / 1024))


# ============================================================================ main

def main(argv: list[str]) -> None:
    wanted = argv or ["music", "ambience", "sfx"]

    def want(cat: str, name: str) -> bool:
        return cat in wanted or ("%s:%s" % (cat, name)) in wanted

    for key in WORLDS:
        if want("music", key):
            write_ogg(os.path.join(MUSIC_DIR, key + ".ogg"), compose(key), 3)
    for key in ("foundations", "hollow_sky", "gardens", "horizon"):
        if want("ambience", key):
            write_ogg(os.path.join(MUSIC_DIR, "amb_" + key + ".ogg"), ambience(key), 2)
    for name in ["step"] + list(SFX.keys()):
        if want("sfx", name):
            for out_name, x in render_sfx(name):
                write_ogg(os.path.join(SFX_DIR, out_name + ".ogg"), x, 4)


if __name__ == "__main__":
    main(sys.argv[1:])
