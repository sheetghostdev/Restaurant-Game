"""Shared DSP toolkit for the Mise en Chaos audio generator.

Oscillators, filtered noise, modal resonators, envelopes, a tempo grid with
swing and humanisation, a stereo mix bus with circular reverb, WAV/OGG
writers, and loudness measurement (ITU-R BS.1770 style).  Everything is
numpy/scipy; nothing here reads a sample or a recording.
"""
from __future__ import annotations

import argparse
import math
import shutil
import subprocess
import sys
import time
import wave
import zlib
from pathlib import Path

import numpy as np

try:
    from scipy import signal as sps
except ImportError:  # pragma: no cover
    sys.exit("generate_audio.py needs scipy:  pip install numpy scipy")

SR = 44100
TAU = 2.0 * np.pi
ROOT = Path(__file__).resolve().parents[2]
SFX_DIR = ROOT / "audio" / "sfx"
MUSIC_DIR = ROOT / "audio" / "music"


# =============================================================================
# Basic helpers
# =============================================================================

def ns(seconds):
    """Seconds -> number of samples."""
    return max(1, int(round(seconds * SR)))


def tvec(n):
    return np.arange(n) / SR


def rng_for(name, salt=0):
    """Deterministic RNG per asset (crc32 is stable across runs/platforms)."""
    return np.random.default_rng(zlib.crc32(name.encode()) + salt)


def dbg(db):
    """dB -> linear gain."""
    return 10.0 ** (db / 20.0)


def mtof(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def smoothstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def norm(x, peak=1.0):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def unit(x):
    """Scale to unit standard deviation (for mixing noise beds by RMS)."""
    s = np.std(x)
    return x / s if s > 0 else x


def pad(x, n):
    if len(x) >= n:
        return x[:n]
    return np.concatenate([x, np.zeros(n - len(x))])


def loguniform(rng, lo, hi):
    return float(np.exp(rng.uniform(np.log(lo), np.log(hi))))


def add_at(buf, x, start, gain=1.0, wrap=False):
    """Mix ``x`` into ``buf`` at sample ``start``; with wrap=True it wraps
    around the end of the buffer (used to build seamless loops)."""
    start = int(round(start))
    n = len(buf)
    k = min(len(x) // 4, 110)  # ~2.5 ms raised-cosine tail: no truncation clicks
    if k > 1:
        x = x.copy()
        x[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    if wrap:
        pos = start % n
        x = x * gain
        while len(x):
            k = min(n - pos, len(x))
            buf[pos:pos + k] += x[:k]
            x = x[k:]
            pos = 0
        return buf
    if start < 0:
        x = x[-start:]
        start = 0
    k = min(n - start, len(x))
    if k > 0:
        buf[start:start + k] += gain * x[:k]
    return buf


def at(buf, x, t, gain=1.0, wrap=False):
    """Like add_at but with the start time in seconds."""
    return add_at(buf, x, t * SR, gain, wrap)


# =============================================================================
# Filters
# =============================================================================

def _sos(btype, freq, order):
    nyq = SR / 2.0
    if np.ndim(freq) == 0:
        wn = min(max(freq / nyq, 1e-5), 0.99)
    else:
        wn = [min(max(f / nyq, 1e-5), 0.99) for f in freq]
    return sps.butter(order, wn, btype=btype, output="sos")


def lp(x, fc, order=2):
    return sps.sosfilt(_sos("lowpass", fc, order), x)


def hp(x, fc, order=2):
    return sps.sosfilt(_sos("highpass", fc, order), x)


def bp(x, lo, hi, order=2):
    return sps.sosfilt(_sos("bandpass", (lo, hi), order), x)


def rbj(kind, f0, q=0.707, gain_db=0.0):
    """RBJ cookbook biquad coefficients."""
    w0 = TAU * min(max(f0, 10.0), SR * 0.45) / SR
    cw, sw = math.cos(w0), math.sin(w0)
    alpha = sw / (2.0 * q)
    if kind == "lp":
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "hp":
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "bp":  # constant 0 dB peak gain
        b = [alpha, 0.0, -alpha]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "peak":
        A = 10 ** (gain_db / 40.0)
        b = [1 + alpha * A, -2 * cw, 1 - alpha * A]
        a = [1 + alpha / A, -2 * cw, 1 - alpha / A]
    else:
        raise ValueError(kind)
    return np.array(b) / a[0], np.array(a) / a[0]


def biquad(x, kind, f0, q=0.707, gain_db=0.0):
    b, a = rbj(kind, f0, q, gain_db)
    return sps.lfilter(b, a, x)


def sweep(x, kind, f_arr, q=0.707, block=64):
    """Time-varying biquad (coefficients updated every ``block`` samples)."""
    f_arr = np.broadcast_to(np.asarray(f_arr, float), x.shape)
    y = np.empty_like(x)
    zi = np.zeros(2)
    for i in range(0, len(x), block):
        j = min(i + block, len(x))
        b, a = rbj(kind, float(f_arr[(i + j - 1) // 2]), q)
        y[i:j], zi = sps.lfilter(b, a, x[i:j], zi=zi)
    return y


def cfilt(x, lo=None, hi=None, order=2):
    """Zero-phase *circular* Butterworth-magnitude filter done with an FFT.
    Because it is circular, a loop stays perfectly seamless after filtering."""
    n = x.shape[-1]
    f = np.fft.rfftfreq(n, 1.0 / SR)
    H = np.ones_like(f)
    if hi is not None:
        H /= np.sqrt(1.0 + (f / hi) ** (2 * order))
    if lo is not None:
        H /= np.sqrt(1.0 + (lo / np.maximum(f, 1e-9)) ** (2 * order))
        H[0] = 0.0
    return np.fft.irfft(np.fft.rfft(x, axis=-1) * H, n, axis=-1)


def cconv(x, ir):
    """Circular convolution: a reverb tail that runs past the loop end wraps
    around to the loop start (seamless loops)."""
    n = len(x)
    return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir, n), n)


# =============================================================================
# Sources: noise, oscillators, envelopes, resonators
# =============================================================================

def white(n, rng):
    return rng.standard_normal(n)


def colored(n, rng, slope_db_per_oct):
    """Circular spectrally-shaped noise (-3 = pink, -6 = brown), unit std."""
    X = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1.0 / SR)
    f[0] = f[1]
    X *= (f / 1000.0) ** (slope_db_per_oct / 6.0206)
    X[0] = 0.0
    return unit(np.fft.irfft(X, n))


def slow_noise(n, rng, hz, lo=None):
    """Smooth, *periodic* random modulation signal in [-1, 1]."""
    return norm(cfilt(rng.standard_normal(n), lo=lo, hi=hz, order=3))


def env_perc(n, attack=0.002, decay=0.1):
    """Smooth attack then exponential decay (decay = time constant, s)."""
    t = tvec(n)
    a = smoothstep(t / attack) if attack > 0 else np.ones(n)
    return a * np.exp(-np.maximum(t - attack, 0.0) / decay)


def env_lin(n, points):
    """Piecewise-linear envelope from [(time_s, value), ...]."""
    ts, vs = zip(*points)
    return np.interp(tvec(n), ts, vs)


def phase_of(freq, n=None):
    """Integrated phase (radians) of a (possibly time-varying) frequency."""
    f = np.full(n, float(freq)) if np.ndim(freq) == 0 else np.asarray(freq, float)
    ph = np.cumsum(f) * (TAU / SR)
    return ph - ph[0]


def additive(freq, amps, n=None, maxf=15000.0):
    """Band-limited additive oscillator: sum_k amps[k-1] * sin(k * phase)."""
    f = np.full(n, float(freq)) if np.ndim(freq) == 0 else np.asarray(freq, float)
    ph = phase_of(f)
    out = np.zeros(len(f))
    for k, a in enumerate(amps, 1):
        if a == 0:
            continue
        fk = f * k
        if np.min(fk) >= maxf:
            break
        g = np.clip((maxf - fk) / (0.15 * maxf), 0.0, 1.0)
        out += a * g * np.sin(k * ph)
    return out


def modal(n, modes, attack=0.0006):
    """Struck-object resonator: sum of exponentially decaying sinusoids.
    modes = [(freq_hz, amplitude, decay_time_constant_s), ...]
    Partials above ~9 kHz are gently attenuated so nothing gets piercing."""
    t = tvec(n)
    out = np.zeros(n)
    for f, a, tau in modes:
        if f >= 16000 or a == 0:
            continue
        a /= math.sqrt(1.0 + (f / 9000.0) ** 4)
        out += a * np.exp(-t / tau) * np.sin(TAU * f * t)
    if attack > 0:
        out *= smoothstep(t / attack)
    return out


def click(n, rng, fc=4000.0, tau=0.0015):
    """Soft transient tick (low-passed noise burst)."""
    return lp(white(n, rng), fc, 2) * env_perc(n, 0.0002, tau)


def thump(n, f_end, start_ratio=1.8, tau=0.08, sweep_tau=0.015):
    """Low sine 'thud' with a fast downward pitch sweep."""
    t = tvec(n)
    f = f_end * (1.0 + (start_ratio - 1.0) * np.exp(-t / sweep_tau))
    return np.sin(phase_of(f)) * env_perc(n, 0.001, tau)


def wood(n, f0, rng, decay=0.04, bright=1.0):
    """Wooden knock (inharmonic plate-ish modes + tick)."""
    ratios = (1.0, 1.62, 2.43, 3.51, 4.9)
    amps = (1.0, 0.6, 0.38, 0.22 * bright, 0.12 * bright)
    modes = [(f0 * r * (1 + 0.01 * rng.standard_normal()), a, decay / (1 + 0.6 * i))
             for i, (r, a) in enumerate(zip(ratios, amps))]
    return modal(n, modes) + 0.25 * bright * click(n, rng, 3500, 0.002)


def ceramic(n, f0, rng, decay=0.25):
    """Plate / cup clink."""
    ratios = (1.0, 1.49, 2.18, 2.87, 3.71)
    amps = (1.0, 0.7, 0.5, 0.33, 0.2)
    modes = [(f0 * r * (1 + 0.008 * rng.standard_normal()), a, decay / (1 + 0.5 * i))
             for i, (r, a) in enumerate(zip(ratios, amps))]
    return modal(n, modes) + 0.2 * click(n, rng, 7000, 0.001)


def metal(n, f0, rng, decay=0.2, ratios=(1.0, 2.76, 5.40, 8.93), amps=(1.0, 0.45, 0.2, 0.08)):
    """Metal bar / tool clank."""
    modes = [(f0 * r * (1 + 0.004 * rng.standard_normal()), a, decay / (1 + 0.8 * i))
             for i, (r, a) in enumerate(zip(ratios, amps))]
    return modal(n, modes) + 0.15 * click(n, rng, 6000, 0.001)


def small_bell(n, f0, decay=0.5):
    """Small brass bell (slightly beating fundamental + inharmonic partials)."""
    modes = [(f0, 1.0, decay), (f0 * 1.0028, 0.5, decay * 0.9), (f0 * 2.04, 0.22, decay * 0.4),
             (f0 * 2.76, 0.3, decay * 0.3), (f0 * 4.1, 0.1, decay * 0.15), (f0 * 5.4, 0.05, decay * 0.1)]
    return modal(n, modes, attack=0.0004)


def glock(n, f0, decay=0.35, vel=1.0):
    """Glockenspiel / chime bar (free-free bar partials)."""
    modes = [(f0, 1.0, decay), (f0 * 2.76, 0.25 * vel, decay * 0.25), (f0 * 5.40, 0.08 * vel, decay * 0.08)]
    return modal(n, modes, attack=0.0005)


def fm_bell(n, f, ratio=3.5, index=1.8, idx_tau=0.15, tau=0.6):
    t = tvec(n)
    idx = index * np.exp(-t / idx_tau) + 0.15
    return np.sin(TAU * f * t + idx * np.sin(TAU * f * ratio * t)) * env_perc(n, 0.001, tau)


def bubble(f0, amp=1.0, xi=0.1):
    """Liquid bubble 'blip' (van den Doel's Minnaert bubble model):
    exponentially decaying sine whose pitch rises as the bubble surfaces."""
    d = 0.13 * f0 + 0.0072 * f0 ** 1.5
    n = ns(min(5.0 / d, 0.25))
    t = tvec(n)
    f = f0 * (1.0 + xi * d * t)
    return amp * np.sin(phase_of(f)) * np.exp(-d * t) * smoothstep(t / 0.0015)


def crackle(rng, f_lo, f_hi, tau=(0.0008, 0.003)):
    """Single crackle/pop: tiny damped resonance plus a noise grain."""
    f = loguniform(rng, f_lo, f_hi)
    tc = rng.uniform(*tau)
    n = ns(tc * 6)
    t = tvec(n)
    x = np.sin(TAU * f * t + rng.uniform(0, TAU)) * np.exp(-t / tc)
    x += 0.5 * white(n, rng) * np.exp(-t / (tc * 0.5))
    return x * smoothstep(t / 0.0002)


def grains(n, rng, count, span, lo, hi, gdur=(0.003, 0.012), amp_tau=None, t0=0.0):
    """Granular rustle: many short noise grains, band-passed."""
    out = np.zeros(n)
    for _ in range(count):
        ti = t0 + rng.random() * span
        gl = max(4, ns(rng.uniform(*gdur)))
        g = white(gl, rng) * np.hanning(gl)
        a = rng.uniform(0.3, 1.0)
        if amp_tau:
            a *= np.exp(-(ti - t0) / amp_tau)
        at(out, g * a, ti)
    return bp(out, lo, hi, 2)


# --- simple vocal (formant) synthesis: used for the crowd and customer sounds --

VOWELS = {  # F1, F2, F3 in Hz
    "a": (730, 1090, 2440), "e": (530, 1840, 2480), "i": (300, 2200, 2900),
    "o": (570, 840, 2410), "u": (325, 870, 2250), "@": (500, 1500, 2500),
}


def voice(f0, formants, amp, bw=(90.0, 110.0, 170.0), gains=(1.0, 0.5, 0.25), tilt=1.0, maxf=4500.0):
    """Additive 'vocal' tone.  f0 and the formants may be per-sample arrays.
    Each harmonic is weighted by a sum-of-Lorentzians spectral envelope."""
    f0 = np.asarray(f0, float)
    n = len(f0)
    ph = phase_of(f0)
    F = [np.broadcast_to(np.asarray(Fi, float), (n,)) for Fi in formants]
    out = np.zeros(n)
    K = int(maxf / max(np.min(f0), 40.0))
    for k in range(1, K + 1):
        fk = k * f0
        g = np.zeros(n)
        for Fi, Bi, Ai in zip(F, bw, gains):
            g += Ai / (1.0 + ((fk - Fi) / Bi) ** 2)
        g *= np.clip((maxf - fk) / 600.0, 0.0, 1.0) / k ** tilt
        out += g * np.sin(k * ph)
    return out * amp


# =============================================================================
# Output: WAV / OGG writers and final processing
# =============================================================================

_DC_SOS = sps.butter(2, 18.0 / (SR / 2.0), "highpass", output="sos")


def trim_tail(x, thresh_db=-60.0):
    a = np.abs(x)
    idx = np.nonzero(a > a.max() * dbg(thresh_db))[0]
    if len(idx) == 0:
        return x
    return x[:min(len(x), idx[-1] + 1 + ns(0.01))]


def finalize_oneshot(x, peak_db=-1.0, fade_in=0.0015, fade_out=0.012):
    """DC-block, trim trailing silence, click-free fades, peak-normalize."""
    x = sps.sosfilt(_DC_SOS, np.asarray(x, float))
    x = trim_tail(x)
    fi = min(ns(fade_in), len(x) // 4)
    fo = min(ns(fade_out), len(x) // 3)
    if fi > 1:
        x[:fi] *= np.sin(np.linspace(0, np.pi / 2, fi)) ** 2
    if fo > 1:
        x[-fo:] *= np.cos(np.linspace(0, np.pi / 2, fo)) ** 2
    return norm(x, dbg(peak_db))


def finalize_loop(x, peak_db=-1.0):
    """Circular DC/sub-sonic removal (keeps the seam intact) + peak-normalize."""
    x = cfilt(np.asarray(x, float), lo=20.0, order=2)
    return norm(x, dbg(peak_db))


def write_wav(path, x):
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.clip(np.round(x * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


def ffmpeg_bin():
    exe = shutil.which("ffmpeg")
    if not exe:
        sys.exit("ffmpeg (with libvorbis) is required to write the music .ogg files")
    return exe


def write_ogg(path, stereo, quality=5):
    """stereo: float array (2, n).  Encoded with libvorbis at ``quality``."""
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.ascontiguousarray(stereo.T.astype("<f4"))
    cmd = [ffmpeg_bin(), "-hide_banner", "-loglevel", "error", "-y",
           "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "pipe:0",
           "-c:a", "libvorbis", "-q:a", str(quality), "-map_metadata", "-1",
           "-fflags", "+bitexact", "-flags:a", "+bitexact", str(path)]
    subprocess.run(cmd, input=data.tobytes(), check=True)



# =============================================================================
# Music: instruments
# =============================================================================

def inst_epiano(f, dur, vel, rng):
    """Tine electric piano (1:1 FM with decaying index + bell partial + tine)."""
    n = ns(dur + 0.25)
    t = tvec(n)
    decay = float(np.clip(2.2 * (220.0 / f) ** 0.5, 0.5, 3.0))
    amp = smoothstep(t / 0.002) * np.exp(-t / decay)
    off = t > dur
    amp[off] *= np.exp(-(t[off] - dur) / 0.06)
    idx = (0.3 + 1.6 * vel) * np.exp(-t / 0.3) + 0.15
    ph = TAU * f * t
    x = np.sin(ph + idx * np.sin(ph))
    x += 0.25 * vel * np.sin(2 * ph) * np.exp(-t / 0.5)
    if f * 6.9 < 14000:
        x += 0.06 * vel * np.sin(6.9 * ph) * np.exp(-t / 0.012)
    return vel * amp * x


def inst_vibes(f, dur, vel, rng):
    """Vibraphone bar (1 : 4 : 10 partials) with soft mallet."""
    n = ns(dur + 0.35)
    t = tvec(n)
    d1 = float(np.clip(3.0 * (440.0 / f) ** 0.4, 0.8, 4.0))
    x = np.sin(TAU * f * t) * np.exp(-t / d1)
    if 4 * f < 15000:
        x += 0.22 * vel * np.sin(TAU * 4 * f * t) * np.exp(-t / (d1 * 0.12))
    if 10 * f < 9000:
        x += 0.05 * vel * np.sin(TAU * 10 * f * t) * np.exp(-t / 0.03)
    x *= smoothstep(t / 0.0015)
    x += 0.05 * vel * norm(lp(white(n, rng), 2500)) * np.exp(-t / 0.004)
    off = t > dur
    x[off] *= np.exp(-(t[off] - dur) / 0.1)
    return vel * x


def inst_pluck(f, dur, vel, rng, bright=1.0, tau0=1.0, pos=0.2, maxf=5000.0, noise=0.08):
    """Plucked string (additive; higher harmonics decay faster)."""
    n = ns(dur + 0.08)
    t = tvec(n)
    x = np.zeros(n)
    for k in range(1, int(min(40, maxf / f)) + 1):
        a = abs(math.sin(math.pi * k * pos)) / k ** 1.15
        tau = tau0 / (1 + 0.35 * (k - 1) ** 1.5 / bright)
        fk = f * k * math.sqrt(1 + 0.0002 * k * k)
        x += a * np.exp(-t / tau) * np.sin(TAU * fk * t)
    x *= smoothstep(t / 0.004)
    x += noise * bright * norm(lp(white(n, rng), 900 + 1500 * bright)) * np.exp(-t / 0.008)
    off = t > dur
    x[off] *= np.exp(-(t[off] - dur) / 0.035)
    return vel * x


def inst_bass(f, dur, vel, rng):  # plucky upright-ish (groove)
    return inst_pluck(f, dur, vel, rng, bright=1.0, tau0=0.9, pos=0.22, maxf=4000)


def inst_softbass(f, dur, vel, rng):  # round and warm (base / closing)
    return inst_pluck(f, dur, vel, rng, bright=0.4, tau0=1.3, pos=0.3, maxf=2000, noise=0.04)


def inst_comp(f, dur, vel, rng):  # short muted-guitar style chord stab
    return inst_pluck(f, dur, vel, rng, bright=1.6, tau0=0.16, pos=0.17, maxf=6000, noise=0.12)


def inst_brass(f, dur, vel, rng):
    """Brassy section stab: additive saw with a fast 'blat' brightness envelope."""
    n = ns(dur + 0.1)
    t = tvec(n)
    env = smoothstep(t / 0.03) * (0.8 + 0.2 * np.exp(-t / 0.1))
    off = t > dur
    env[off] *= np.exp(-(t[off] - dur) / 0.045)
    bright = (1 - np.exp(-t / 0.025)) * (0.6 + 0.4 * np.exp(-t / 0.12))
    cutoff = f * (1.0 + (2.0 + 4.5 * vel) * bright)
    out = np.zeros(n)
    for det, g in ((1.0, 1.0), (1.0035, 0.7), (0.9968, 0.6)):
        ph = phase_of(f * det * (1 - 0.025 * np.exp(-t / 0.03)))
        for k in range(1, int(7000 / f) + 1):
            out += g / k / np.sqrt(1 + (k * f / cutoff) ** 4) * np.sin(k * ph)
    return vel * np.tanh(0.6 * out * env)


# ---- drums ------------------------------------------------------------------

def drum_kick(vel, rng):
    n = ns(0.45)
    t = tvec(n)
    x = np.sin(phase_of(56 + 70 * np.exp(-t / 0.03))) * np.exp(-t / 0.18) * smoothstep(t / 0.001)
    x += 0.25 * norm(lp(white(n, rng), 2500)) * np.exp(-t / 0.004)
    return vel * np.tanh(1.3 * x) / np.tanh(1.3)


def drum_brush(vel, rng):
    n = ns(0.35)
    t = tvec(n)
    nz = norm(lp(hp(white(n, rng), 700), 4800))
    x = nz * smoothstep(t / 0.008) * np.exp(-t / 0.085) + 0.3 * np.sin(TAU * 185 * t) * np.exp(-t / 0.05)
    return vel * x


def drum_snare_lofi(vel, rng):
    n = ns(0.3)
    t = tvec(n)
    x = 0.8 * norm(bp(white(n, rng), 900, 5000)) * smoothstep(t / 0.002) * np.exp(-t / 0.07)
    x += 0.5 * np.sin(TAU * 200 * t) * np.exp(-t / 0.04) + 0.3 * modal(n, [(1650, 1, 0.012), (3200, 0.4, 0.006)])
    return vel * x


def drum_hat(vel, rng, decay=0.04):
    n = ns(decay * 6 + 0.01)
    t = tvec(n)
    nz = norm(lp(hp(white(n, rng), 5000, 2), 9000, 2))
    ring = 0.1 * (np.sin(TAU * 6100 * t) + np.sin(TAU * 7900 * t + 1.0))
    return vel * (nz + ring) * smoothstep(t / 0.0006) * np.exp(-t / decay)


def drum_shaker(vel, rng):
    n = ns(0.12)
    t = tvec(n)
    return vel * norm(bp(white(n, rng), 3000, 7500)) * smoothstep(t / 0.012) * np.exp(-t / 0.03)


def drum_tom(f, vel, rng):
    n = ns(0.5)
    t = tvec(n)
    x = np.sin(phase_of(f * (1 + 0.4 * np.exp(-t / 0.03)))) * np.exp(-t / 0.2) * smoothstep(t / 0.001)
    x += 0.2 * norm(lp(white(n, rng), 1500)) * np.exp(-t / 0.02)
    return vel * x


# =============================================================================
# Music: sequencing, mixing, reverb
# =============================================================================

NOTE_BASE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def note_num(name):
    semi = NOTE_BASE[name[0]]
    i = 1
    while i < len(name) and name[i] in "#b":
        semi += 1 if name[i] == "#" else -1
        i += 1
    return semi + 12 * (int(name[i:]) + 1)


def parse_melody(bars, vel=0.8):
    """One string per 4/4 bar, tokens 'Name:beats', 'r' = rest."""
    events = []
    for bi, bar in enumerate(bars):
        beat = 0.0
        for tok in bar.split():
            name, d = tok.split(":")
            d = float(d)
            if name != "r":
                accent = (1.0 if abs(beat % 1) < 1e-9 else 0.88) * (1.06 if d >= 1 else 1.0)
                events.append((bi * 4 + beat, d, note_num(name), min(1.0, vel * accent)))
            beat += d
        assert abs(beat - 4) < 1e-6, f"melody bar {bi + 1} has {beat} beats"
    return events


def make_ir(seconds, t60, seed, predelay=0.015, bright_hz=7000.0, dark_hz=2000.0):
    """Stereo reverb impulse response: decaying noise that darkens over time,
    a few early reflections, unit energy per channel."""
    rng = np.random.default_rng(seed)
    n = ns(seconds)
    t = tvec(n)
    pd = ns(predelay)
    out = np.zeros((2, n + pd))
    for ch in range(2):
        nz = rng.standard_normal(n)
        w = np.exp(-t / (t60 * 0.25))
        tail = (w * lp(nz, bright_hz) + (1 - w) * lp(nz, dark_hz)) * 10 ** (-3 * t / t60)
        tail *= smoothstep(t / 0.02)
        for _ in range(8):
            k = ns(rng.uniform(0.004, 0.06))
            tail[k] += rng.choice([-1, 1]) * rng.uniform(0.5, 1.5) * np.std(tail[:ns(0.1)]) * 6
        tail *= smoothstep(t / 0.001)
        out[ch, pd:] = tail
    out /= np.sqrt(np.sum(out ** 2, axis=1, keepdims=True))
    return out


def active_rms(x, block=4096):
    """RMS over the 'active' (non-silent) parts of a track."""
    nb = len(x) // block
    if nb == 0:
        return float(np.sqrt(np.mean(x ** 2)) + 1e-12)
    r = np.sqrt(np.mean(x[:nb * block].reshape(nb, block) ** 2, axis=1))
    act = r[r > r.max() * dbg(-30)]
    return float(np.sqrt(np.mean(act ** 2)) + 1e-12)


class Song:
    """Tempo grid with swing, humanization and circular (loopable) tracks."""

    def __init__(self, bpm, bars, swing=0.6, seed=1, tail=6.0):
        self.bpm, self.bars, self.swing = bpm, bars, swing
        self.spb = SR * 60.0 / bpm
        self.beats = bars * 4
        self.N = int(round(self.beats * self.spb))
        self.tail = ns(tail)
        self.rng = np.random.default_rng(seed)

    def sample(self, beat, jitter_ms=0.0):
        """Beat position -> sample position, with swung 8ths (and 16ths)."""
        b = math.floor(beat + 1e-9)
        fr = beat - b
        s = self.swing
        fr2 = fr / 0.5 * s if fr < 0.5 else s + (fr - 0.5) / 0.5 * (1 - s)
        pos = (b + fr2) * self.spb
        if jitter_ms:
            j = float(np.clip(self.rng.normal(0, jitter_ms), -2.5 * jitter_ms, 2.5 * jitter_ms))
            if abs(beat % self.beats) < 1e-9:
                j = abs(j)  # keep loop-start onsets inside the file (no transient across the seam)
            pos += j * SR / 1000
        return pos

    def secs(self, beat, dur):
        return (self.sample(beat + dur) - self.sample(beat)) / SR

    def track(self):
        return np.zeros(self.N + self.tail)

    def place(self, trk, x, pos):
        add_at(trk, x[:self.tail + self.N - 1], int(round(pos)) % self.N)

    def fold(self, trk):
        """Wrap everything that rings past the loop end back onto the start."""
        y = trk[:self.N].copy()
        r = trk[self.N:]
        y[:len(r)] += r
        return y

    def notes(self, inst, events, jitter=5.0, vel_jit=0.06, strum=0.008, gate=1.0):
        """events: (beat, dur_beats, midi or [midis], velocity).  Returns a folded track."""
        trk = self.track()
        for beat, dur, mids, vel in events:
            mids = [mids] if np.ndim(mids) == 0 else list(mids)
            p0 = self.sample(beat, jitter)
            d = self.secs(beat, dur) * gate
            for j, m in enumerate(sorted(mids)):
                v = float(np.clip(vel * (1 + self.rng.normal(0, vel_jit)), 0.05, 1.0))
                off = j * self.rng.uniform(0, strum) * SR if len(mids) > 1 else 0
                self.place(trk, inst(mtof(m), d, v, self.rng), p0 + off)
        return self.fold(trk)

    def hits(self, fn, events, jitter=3.0, vel_jit=0.08):
        """Drum hits: events = (beat, velocity)."""
        trk = self.track()
        for beat, vel in events:
            v = float(np.clip(vel * (1 + self.rng.normal(0, vel_jit)), 0.02, 1.0))
            self.place(trk, fn(v, self.rng), self.sample(beat, jitter))
        return self.fold(trk)

    def lfo(self, cycles_per_beat, phase=0.0):
        """Tempo-synced LFO with a whole number of cycles per loop."""
        k = round(cycles_per_beat * self.beats)
        return np.sin(TAU * k * np.arange(self.N) / self.N + phase)

    def whistle(self, events, jitter=5.0):
        """Monophonic whistle/flute lead with legato glides, tonguing,
        delayed vibrato and breath noise, rendered as one continuous line."""
        T = self.N + self.tail
        ev = sorted((self.sample(b, jitter), self.sample(b + d) - 0.012 * SR, m, v) for b, d, m, v in events)
        pitch = np.zeros(T)
        amp = np.zeros(T)
        vibd = np.zeros(T)
        scoop = np.zeros(T)
        gap = 0.12 * SR
        for i, (s, e, m, v) in enumerate(ev):
            s = int(s)
            leg_prev = i > 0 and s - ev[i - 1][1] < gap
            nxt = int(ev[i + 1][0]) if i + 1 < len(ev) else None
            leg_next = nxt is not None and nxt - e < gap
            end = nxt if leg_next else min(T, int(e) + ns(0.07))
            L = end - s
            t = tvec(L)
            a = v * (0.9 + 0.1 * np.exp(-t / 0.25))
            if leg_prev:
                a *= 1 - 0.55 * np.exp(-t / 0.02)  # tongued re-articulation
            else:
                a *= smoothstep(t / 0.03)
                scoop[s:end] = -0.45 * np.exp(-t / 0.04)
            if not leg_next:
                k = int(e) - s
                if 0 < k < L:
                    a[k:] *= np.linspace(1, 0, L - k)
            amp[s:end] = a
            pitch[s:end] = m
            vibd[s:end] = 0.22 * smoothstep((t - 0.15) / 0.3)
            if nxt is not None and not leg_next:
                pitch[end:nxt] = ev[i + 1][2]  # pre-load next pitch during rests
        first = int(ev[0][0])
        pitch[:first] = ev[0][2]
        last_end = np.nonzero(amp)[0][-1] + 1
        pitch[last_end:] = ev[-1][2]
        a = math.exp(-1.0 / (0.018 * SR))  # short portamento between legato notes
        pitch = sps.lfilter([1 - a], [1, -a], pitch, zi=[a * pitch[0]])[0]
        vib = vibd * np.sin(TAU * 5.4 * np.arange(T) / SR)
        f = mtof(pitch + scoop + vib)
        ph = phase_of(f)
        tone = np.sin(ph) + 0.12 * np.sin(2 * ph) + 0.035 * np.sin(3 * ph)
        breath = unit(bp(white(T, self.rng), 1500, 5000))
        chiff = np.zeros(T)  # breathy 'tu' at each note start
        for s, e, m, v in ev:
            k = ns(0.04)
            add_at(chiff, v * np.exp(-tvec(k) / 0.012), int(s))
        x = amp * tone + (0.03 * np.sqrt(np.abs(amp)) + 0.08 * chiff) * breath
        return self.fold(x)


class Mix:
    """Stereo mix bus with a shared (circular) reverb send."""

    def __init__(self, song):
        self.song = song
        self.dry = np.zeros((2, song.N))
        self.send = np.zeros(song.N)

    def add(self, mono, level_db, pan=0.0, send=0.0, autopan=None):
        x = mono * (dbg(level_db) / active_rms(mono))
        p = pan + (autopan if autopan is not None else 0.0)
        th = (np.clip(p, -1, 1) + 1) * np.pi / 4
        self.dry[0] += x * np.cos(th)
        self.dry[1] += x * np.sin(th)
        self.send += x * send
        return x

    def add_stereo(self, st, gain=1.0, send=0.0):
        self.dry += st * gain
        self.send += st.mean(axis=0) * gain * send

    def render(self, ir, send_lo=180.0):
        s = cfilt(self.send, lo=send_lo, order=2)
        wet = np.array([cconv(s, ir[0]), cconv(s, ir[1])])
        return self.dry + wet


def pingpong(x, delay, fb=0.35, taps=5):
    """Circular stereo ping-pong delay (seamless on loops)."""
    out = np.zeros((2, len(x)))
    for k in range(1, taps + 1):
        out[(k + 1) % 2] += np.roll(x, k * delay) * fb ** k
    return cfilt(out, lo=300, hi=4500)


def chord_segments(prog):
    segs = []
    for bar, chords in enumerate(prog):
        for j, (b, voicing, root) in enumerate(chords):
            end = chords[j + 1][0] if j + 1 < len(chords) else 4
            segs.append(dict(bar=bar, start=bar * 4 + b, length=end - b, voicing=voicing, root=root))
    return segs


def chord_at(segs, beat):
    total = segs[-1]["start"] + segs[-1]["length"]
    beat %= total
    for s in segs:
        if s["start"] <= beat < s["start"] + s["length"]:
            return s
    return segs[0]


def fifth_below_or_above(root, ceiling=48):
    return root + 7 if root + 7 <= ceiling else root - 5

