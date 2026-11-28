"""Loudness and level measurement shared by the generator and the checker.

* K-weighted loudness after ITU-R BS.1770-4 (pre-filter + RLB high-pass,
  400 ms blocks with 75 % overlap, absolute gate at -70 LUFS and relative
  gate at -10 LU).  Mono files are measured as one channel.
* Momentary maximum (max over 400 ms windows): the useful number for short
  one-shots, which are shorter than the gating blocks.
* True peak: 4x oversampled sample peak (BS.1770 annex 2 style).
"""
from __future__ import annotations

import math

import numpy as np
from scipy import signal as sps

SR = 44100


def _k_filters(fs=SR):
    # Stage 1: high shelf (+4 dB above ~1.7 kHz, models the head).
    G, Q, fc = 3.99984385397, 0.7071752369554193, 1681.9744509555319
    A = 10 ** (G / 40.0)
    w0 = 2 * math.pi * fc / fs
    alpha = math.sin(w0) / (2 * Q)
    cw = math.cos(w0)
    b = [A * ((A + 1) + (A - 1) * cw + 2 * math.sqrt(A) * alpha),
         -2 * A * ((A - 1) + (A + 1) * cw),
         A * ((A + 1) + (A - 1) * cw - 2 * math.sqrt(A) * alpha)]
    a = [(A + 1) - (A - 1) * cw + 2 * math.sqrt(A) * alpha,
         2 * ((A - 1) - (A + 1) * cw),
         (A + 1) - (A - 1) * cw - 2 * math.sqrt(A) * alpha]
    s1 = (np.array(b) / a[0], np.array(a) / a[0])
    # Stage 2: RLB high-pass (~38 Hz).
    Q, fc = 0.5003270373253953, 38.13547087613982
    w0 = 2 * math.pi * fc / fs
    alpha = math.sin(w0) / (2 * Q)
    cw = math.cos(w0)
    b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
    a = [1 + alpha, -2 * cw, 1 - alpha]
    s2 = (np.array(b) / a[0], np.array(a) / a[0])
    return s1, s2


_KF = _k_filters()


def _kweight(x):
    x = np.atleast_2d(np.asarray(x, float))
    (b1, a1), (b2, a2) = _KF
    return sps.lfilter(b2, a2, sps.lfilter(b1, a1, x, axis=-1), axis=-1)


def _block_powers(x, block=0.4, overlap=0.75, circular=False):
    """Per-block channel-summed mean square of the K-weighted signal."""
    x = np.atleast_2d(np.asarray(x, float))
    if circular:  # a loop is heard repeating: measure two passes, keep the second
        n = x.shape[-1]
        y = _kweight(np.concatenate([x, x], axis=-1))[:, n:]
    else:
        y = _kweight(x)
    L = int(round(block * SR))
    hop = max(1, int(round(L * (1 - overlap))))
    n = y.shape[-1]
    if n < L:
        y = np.concatenate([y, np.zeros((y.shape[0], L - n))], axis=-1)
        n = L
    sq = y ** 2
    c = np.concatenate([np.zeros((sq.shape[0], 1)), np.cumsum(sq, axis=-1)], axis=-1)
    starts = np.arange(0, n - L + 1, hop)
    z = (c[:, starts + L] - c[:, starts]) / L
    return z.sum(axis=0)


def _lufs(p):
    return -0.691 + 10 * np.log10(np.maximum(p, 1e-20))


def integrated(x, circular=False):
    """Gated integrated loudness in LUFS (-inf-ish -120 for silence)."""
    p = _block_powers(x, circular=circular)
    p = p[_lufs(p) > -70.0]
    if len(p) == 0:
        return -120.0
    rel = _lufs(np.mean(p)) - 10.0
    p = p[_lufs(p) > rel]
    if len(p) == 0:
        return -120.0
    return float(_lufs(np.mean(p)))


def momentary_max(x):
    """Maximum momentary (400 ms) loudness in LUFS."""
    p = _block_powers(x, overlap=0.9)
    return float(_lufs(np.max(p)))


def true_peak_db(x):
    x = np.atleast_2d(np.asarray(x, float))
    up = sps.resample_poly(x, 4, 1, axis=-1)
    return float(20 * np.log10(max(np.max(np.abs(up)), np.max(np.abs(x)), 1e-12)))


def sample_peak_db(x):
    return float(20 * np.log10(max(np.max(np.abs(x)), 1e-12)))


def dc_offset(x):
    return float(np.max(np.abs(np.atleast_2d(x).mean(axis=-1))))


def band_shares(x):
    """Energy share in sub (<60 Hz), low (60-250), mid (250-4k), high (>4k)."""
    x = np.atleast_2d(np.asarray(x, float)).mean(axis=0)
    X = np.abs(np.fft.rfft(x)) ** 2
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    tot = X.sum() + 1e-20
    edges = [(0, 60), (60, 250), (250, 4000), (4000, SR)]
    return [float(X[(f >= lo) & (f < hi)].sum() / tot) for lo, hi in edges]


def spectral_centroid(x):
    x = np.atleast_2d(np.asarray(x, float)).mean(axis=0)
    X = np.abs(np.fft.rfft(x))
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    return float((X * f).sum() / (X.sum() + 1e-20))
