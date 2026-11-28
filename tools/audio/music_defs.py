"""Music for Mise en Chaos, composed in code.

Three place sets, each made of three bar-aligned, seamlessly looping stems
(``<set>_base``, ``<set>_groove``, ``<set>_rush``) that the game layers with
the phase of the day, plus a title theme, an evening/planning theme, a
results theme and four one-shot stings.

* street  - Main Street:        Bb major, 120 BPM, swung diner swing.
* train   - Dining Car Express:  A minor,  112 BPM, rolling 16th shuffle.
* space   - Orbital Galley:      D lydian, 96 BPM, straight, airy synths.

Every looping track is rendered circularly: note tails, delays and reverb
that run past the loop end wrap around to the start, so the files loop
without a click and without a crossfade.
"""
from __future__ import annotations

import math

import numpy as np

from synth import *  # noqa: F401,F403
import loudness

# =============================================================================
# Harmony helpers: chord symbols -> voicings with voice leading
# =============================================================================

QUAL = {
    "": (0, 4, 7), "6": (0, 4, 7, 9), "maj7": (0, 4, 7, 11), "maj9": (0, 4, 7, 11, 14),
    "69": (0, 4, 7, 9, 14), "7": (0, 4, 7, 10), "9": (0, 4, 7, 10, 14), "13": (0, 4, 10, 14, 21),
    "7b9": (0, 4, 7, 10, 13), "7sus": (0, 5, 7, 10), "9sus": (0, 5, 10, 14), "13sus": (0, 5, 10, 14, 21),
    "m": (0, 3, 7), "m6": (0, 3, 7, 9), "m7": (0, 3, 7, 10), "m9": (0, 3, 7, 10, 14),
    "m11": (0, 3, 10, 14, 17), "dim7": (0, 3, 6, 9), "m7b5": (0, 3, 6, 10),
    "maj7#11": (0, 4, 11, 14, 18), "maj9#11": (0, 4, 7, 11, 14, 18), "add9": (0, 4, 7, 14),
    "sus2": (0, 2, 7), "11": (0, 7, 10, 14, 17), "7#9": (0, 4, 10, 15),
}
PC = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def parse_chord(sym):
    """'Bb6', 'G7b9', 'E/D', 'F#m7b5' -> (root pc, intervals, bass pc)."""
    main, _, slash = sym.partition("/")
    r = PC[main[0]]
    i = 1
    while i < len(main) and main[i] in "#b":
        r += 1 if main[i] == "#" else -1
        i += 1
    q = main[i:]
    ivs = QUAL[q]
    bass = r % 12
    if slash:
        bass = PC[slash[0]] + (1 if slash[1:2] == "#" else -1 if slash[1:2] == "b" else 0)
    return r % 12, ivs, bass % 12


def chord_pcs(sym, rootless=True):
    r, ivs, _ = parse_chord(sym)
    pcs = [(r + iv) % 12 for iv in ivs]
    if rootless and len(pcs) >= 4:
        pcs = pcs[1:]
    if len(pcs) > 4:  # keep 3rd, 7th and the colour tones; drop the plain 5th first
        five = (r + 7) % 12
        if five in pcs:
            pcs.remove(five)
    return list(dict.fromkeys(pcs))[:4]


def voice_lead(pcs, prev, lo, hi):
    """Place pitch classes in [lo, hi] as close as possible to ``prev``."""
    opts = [[m for m in range(lo, hi + 1) if m % 12 == pc] for pc in pcs]
    best, best_cost = None, 1e9
    target = sorted(prev) if prev else None
    center = (lo + hi) / 2

    def rec(i, cur):
        nonlocal best, best_cost
        if i == len(opts):
            s = sorted(cur)
            if s[-1] - s[0] > 14:
                return
            if target and len(target) == len(s):
                cost = sum(abs(a - b) for a, b in zip(s, target))
            else:
                cost = abs(np.mean(s) - (np.mean(target) if target else center)) * len(s)
            if cost < best_cost:
                best, best_cost = s, cost
            return
        for m in opts[i]:
            if m not in cur:
                rec(i + 1, cur + [m])

    rec(0, [])
    return best or sorted(lo + pc for pc in pcs)


class Prog:
    """A chord progression: one string per bar, 1, 2 or 4 symbols per bar
    ('.' repeats the previous symbol)."""

    def __init__(self, bars, lo=52, hi=71, bass_lo=33, bass_hi=50):
        self.segs = []
        prev_sym = None
        for b, s in enumerate(bars):
            toks = s.split()
            step = 4 / len(toks)
            for j, t in enumerate(toks):
                if t == ".":
                    t = prev_sym
                if self.segs and self.segs[-1]["sym"] == t and j > 0:
                    self.segs[-1]["len"] += step
                    continue
                self.segs.append(dict(bar=b, start=b * 4 + j * step, len=step, sym=t))
                prev_sym = t
        prev = None
        pb = None
        for sg in self.segs:
            sg["voicing"] = voice_lead(chord_pcs(sg["sym"]), prev, lo, hi)
            prev = sg["voicing"]
            r, ivs, bass = parse_chord(sg["sym"])
            sg["root_pc"], sg["ivs"], sg["bass_pc"] = r, ivs, bass
            cand = [m for m in range(bass_lo, bass_hi + 1) if m % 12 == bass]
            sg["bass"] = min(cand, key=lambda m: abs(m - (pb if pb else (bass_lo + bass_hi) / 2)))
            pb = sg["bass"]
        self.beats = len(bars) * 4

    def at(self, beat):
        beat %= self.beats
        for s in self.segs:
            if s["start"] <= beat < s["start"] + s["len"] - 1e-9:
                return s
        return self.segs[-1]

    def next_after(self, sg):
        i = self.segs.index(sg)
        return self.segs[(i + 1) % len(self.segs)]

    def tone(self, sg, degree, near):
        """Chord tone (by interval index) placed near a MIDI note."""
        iv = sg["ivs"][degree % len(sg["ivs"])]
        pc = (sg["root_pc"] + iv) % 12
        cand = [m for m in range(near - 7, near + 8) if m % 12 == pc]
        return min(cand, key=lambda m: abs(m - near))


# =============================================================================
# Timing: swing on 8ths or 16ths
# =============================================================================

class Song2(Song):
    def __init__(self, bpm, bars, swing=0.5, unit=0.5, seed=1, tail=7.0):
        super().__init__(bpm, bars, swing=swing, seed=seed, tail=tail)
        self.unit = unit

    def sample(self, beat, jitter_ms=0.0):
        span = 2 * self.unit
        k = math.floor(beat / span + 1e-9)
        fr = (beat - k * span) / span
        s = self.swing
        fr2 = fr / 0.5 * s if fr < 0.5 else s + (fr - 0.5) / 0.5 * (1 - s)
        pos = (k + fr2) * span * self.spb
        if jitter_ms:
            j = float(np.clip(self.rng.normal(0, jitter_ms), -2.5 * jitter_ms, 2.5 * jitter_ms))
            if abs(beat % self.beats) < 1e-9:
                j = abs(j)
            pos += j * SR / 1000
        return pos

    def seconds(self):
        return self.N / SR


# =============================================================================
# Extra instruments
# =============================================================================

def inst_piano(f, dur, vel, rng):
    """Upright-ish piano: inharmonic partials, two-stage decay, two slightly
    detuned strings per note (gentle beating), felt hammer thump."""
    n = ns(dur + 0.35)
    t = tvec(n)
    B = 0.00025 * (f / 261.6) ** 0.5
    x = np.zeros(n)
    kmax = int(min(24, 7500 / f))
    tau0 = float(np.clip(3.2 * (261.6 / f) ** 0.6, 0.6, 6.0))
    bright = 0.6 + 0.8 * vel
    for k in range(1, kmax + 1):
        fk = f * k * math.sqrt(1 + B * k * k)
        a = abs(math.sin(math.pi * k * 0.12)) / k ** (1.45 - 0.35 * bright)
        tk = tau0 / (1 + 0.35 * (k - 1))
        env = 0.72 * np.exp(-t / (0.18 * tk)) + 0.28 * np.exp(-t / tk)
        for det in (-0.0004, 0.0004):
            x += 0.5 * a * env * np.sin(TAU * fk * (1 + det) * t + rng.uniform(0, TAU))
    x *= smoothstep(t / 0.0015)
    x += 0.04 * vel * norm(lp(white(n, rng), 1200)) * np.exp(-t / 0.01)
    off = t > dur
    x[off] *= np.exp(-(t[off] - dur) / 0.09)
    return vel * x


def ks_pluck(f, dur, vel, rng, bright=0.6, decay=1.2, pick=0.13):
    """Karplus-Strong steel string: y[n] = c * (y[n-L] + y[n-L-1]) seeded
    with a filtered noise burst, vectorised one period at a time (every
    sample of a period only depends on the previous period)."""
    n = ns(dur + 0.15)
    L = max(2, int(round(SR / f - 0.5)))
    c = 0.5 * math.exp(-1.0 / (f * decay))
    exc = lp(rng.uniform(-1, 1, L), 1500 + 7000 * bright)
    p = max(1, int(L * pick))
    exc = exc - np.roll(exc, p)  # pick-position comb
    Y = np.zeros(n + 1)  # Y[i + 1] = y[i]; Y[0] = 0
    Y[1:L + 1] = exc
    for s in range(L, n, L):
        e = min(n, s + L)
        Y[1 + s:1 + e] = c * (Y[1 + s - L:1 + e - L] + Y[s - L:e - L])
    y = Y[1:]
    t = tvec(n)
    off = t > dur
    y[off] *= np.exp(-(t[off] - dur) / 0.05)
    return vel * norm(y) * smoothstep(t / 0.001)


def inst_guitar(f, dur, vel, rng):
    return ks_pluck(f, dur, vel, rng, bright=0.45 + 0.3 * vel, decay=1.4)


def inst_banjo(f, dur, vel, rng):
    y = ks_pluck(f, dur, vel, rng, bright=0.95, decay=0.45, pick=0.08)
    return biquad(y, "peak", 2200, 1.2, 5.0)


def inst_pad(f, dur, vel, rng, cutoff=2400.0, attack=0.6, release=1.4):
    """Warm detuned-saw pad, slow attack and release."""
    n = ns(dur + release)
    t = tvec(n)
    x = np.zeros(n)
    for cents in (-8.0, 0.0, 7.0):
        fd = f * 2 ** (cents / 1200)
        ph0 = rng.uniform(0, TAU)
        vib = 1 + 0.0015 * np.sin(TAU * rng.uniform(0.15, 0.35) * t + rng.uniform(0, TAU))
        ph = phase_of(fd * vib) + ph0
        for k in range(1, int(cutoff * 1.6 / f) + 2):
            a = 1.0 / k / math.sqrt(1 + (k * f / cutoff) ** 4)
            x += a * np.sin(k * ph)
    env = smoothstep(t / attack)
    off = t > dur
    env[off] *= np.exp(-(t[off] - dur) / (release / 3))
    return vel * x * env / 3


def inst_bell(f, dur, vel, rng):
    """Soft FM bell for arpeggios (space)."""
    n = ns(min(dur, 1.2) + 1.6)
    t = tvec(n)
    idx = (0.6 + 1.4 * vel) * np.exp(-t / 0.25) + 0.2
    x = np.sin(TAU * f * t + idx * np.sin(TAU * f * 2.0 * t))
    x += 0.15 * np.sin(TAU * f * 4.01 * t) * np.exp(-t / 0.15)
    return vel * x * env_perc(n, 0.002, 0.9)


def inst_synth_bass(f, dur, vel, rng):
    """Round synth bass: square + sub sine, low-passed with a short
    filter envelope."""
    n = ns(dur + 0.08)
    t = tvec(n)
    ph = TAU * f * t
    cut = 250 + 900 * vel * np.exp(-t / 0.09)
    x = np.zeros(n)
    for k in range(1, 12, 2):
        if k * f >= 4000:
            break
        g = 1.0 / np.sqrt(1 + (k * f / cut) ** 4)
        x += g * np.sin(k * ph) / k
    x += 0.6 * np.sin(ph)
    env = smoothstep(t / 0.004)
    off = t > dur
    env[off] *= np.exp(-(t[off] - dur) / 0.02)
    return vel * x * env


def inst_sub(f, dur, vel, rng):
    n = ns(dur + 0.3)
    t = tvec(n)
    env = smoothstep(t / 0.05)
    off = t > dur
    env[off] *= np.exp(-(t[off] - dur) / 0.1)
    return vel * (np.sin(TAU * f * t) + 0.12 * np.sin(TAU * 2 * f * t)) * env


def inst_arp(f, dur, vel, rng):
    """Short filtered-saw pluck for sequenced arpeggios."""
    n = ns(dur + 0.25)
    t = tvec(n)
    cut = 600 + 3500 * vel * np.exp(-t / 0.05)
    ph = TAU * f * t + rng.uniform(0, TAU)
    x = np.zeros(n)
    for k in range(1, int(6000 / f) + 1):
        x += np.sin(k * ph) / k / np.sqrt(1 + (k * f / cut) ** 4)
    return vel * x * env_perc(n, 0.002, 0.16)


def inst_reed_pad(f, dur, vel, rng):
    """Pump-organ / accordion chord bed with bellows tremolo."""
    n = ns(dur + 0.2)
    t = tvec(n)
    ph = phase_of(f * (1 + 0.002 * np.sin(TAU * 5.2 * t)))
    x = sum(w * np.sin(k * ph) for k, w in ((1, 1), (2, 0.6), (3, 0.5), (4, 0.25), (5, 0.2), (6, 0.08)) if k * f < 6000)
    x2 = np.sin(TAU * f * 1.003 * t) * 0.5
    env = smoothstep(t / 0.06) * (0.9 + 0.1 * np.sin(TAU * 4.6 * t))
    off = t > dur
    env[off] *= np.exp(-(t[off] - dur) / 0.06)
    return vel * (x + x2) * env


def inst_choir(f, dur, vel, rng):
    """Wordless 'ah' pad (formant synthesis), for the legendary sting."""
    n = ns(dur + 0.8)
    t = tvec(n)
    f0 = f * (1 + 0.004 * np.sin(TAU * 5.0 * t + rng.uniform(0, TAU)))
    x = voice(f0, VOWELS["a"], np.ones(n), maxf=5000)
    env = smoothstep(t / 0.35)
    off = t > dur
    env[off] *= np.exp(-(t[off] - dur) / 0.25)
    return vel * x * env


# ---- extra drums ----------------------------------------------------------------

def drum_snare(vel, rng):
    n = ns(0.35)
    t = tvec(n)
    tone = np.sin(phase_of(190 * (1 + 0.25 * np.exp(-t / 0.01)))) * np.exp(-t / 0.05)
    tone += 0.5 * np.sin(TAU * 330 * t) * np.exp(-t / 0.03)
    wires = norm(bp(white(n, rng), 1500, 8000)) * np.exp(-t / (0.06 + 0.06 * vel))
    return vel * (0.6 * tone + 0.8 * wires) * smoothstep(t / 0.0007)


def drum_rim(vel, rng):
    n = ns(0.12)
    x = modal(n, [(1750, 1, 0.012), (2600, 0.5, 0.008), (480, 0.6, 0.015)])
    return vel * (x + 0.3 * click(n, rng, 7000, 0.0008))


def drum_ride(vel, rng):
    n = ns(1.4)
    t = tvec(n)
    modes = [(f, a, d) for f, a, d in ((2950, 0.5, 0.9), (3720, 0.45, 0.7), (4630, 0.35, 0.6),
                                        (5480, 0.3, 0.5), (6900, 0.2, 0.35), (1180, 0.25, 0.5))]
    x = modal(n, [(f * (1 + 0.003 * rng.standard_normal()), a, d) for f, a, d in modes])
    x += 0.5 * norm(hp(white(n, rng), 5000)) * np.exp(-t / 0.05)
    return vel * x


def drum_crash(vel, rng):
    n = ns(2.2)
    t = tvec(n)
    nz = norm(hp(white(n, rng), 2500)) * (0.6 * np.exp(-t / 0.08) + 0.4 * np.exp(-t / 0.7))
    shimmer = modal(n, [(f, 0.3, 0.8) for f in rng.uniform(3000, 9000, 8)])
    return vel * lp(nz + 0.5 * shimmer, 11000) * smoothstep(t / 0.002)


def drum_clap(vel, rng):
    n = ns(0.4)
    t = tvec(n)
    x = np.zeros(n)
    for k, o in enumerate((0.0, 0.009, 0.019, 0.03)):
        m = ns(0.02 if k < 3 else 0.25)
        b = norm(bp(white(m, rng), 900, 3200)) * np.exp(-tvec(m) / (0.004 if k < 3 else 0.06))
        at(x, b * (0.7 if k < 3 else 1.0), o)
    return vel * x


def drum_kick_synth(vel, rng):
    n = ns(0.5)
    t = tvec(n)
    x = np.sin(phase_of(46 + 110 * np.exp(-t / 0.025))) * np.exp(-t / 0.28) * smoothstep(t / 0.001)
    x += 0.15 * norm(bp(white(n, rng), 2000, 6000)) * np.exp(-t / 0.003)
    return vel * x


def drum_tamb(vel, rng):
    n = ns(0.25)
    t = tvec(n)
    jing = modal(n, [(f, 1, 0.05) for f in rng.uniform(5500, 10000, 6)])
    x = 0.6 * jing + 0.5 * norm(bp(white(n, rng), 5000, 11000)) * np.exp(-t / 0.04)
    return vel * x * smoothstep(t / 0.003)


def drum_chug(vel, rng):
    """Short brush 'chuff' for the train beat."""
    n = ns(0.12)
    t = tvec(n)
    nz = norm(lp(hp(white(n, rng), 900), 6000))
    return vel * nz * smoothstep(t / 0.004) * np.exp(-t / 0.028)


def drum_hat_open(vel, rng):
    return drum_hat(vel, rng, decay=0.18)


# =============================================================================
# A monophonic expressive lead (trumpet / harmonica / glide synth)
# =============================================================================

def lead_line(song, events, timbre, jitter=5.0, porta=0.02, vib_rate=5.4, vib_depth=0.2,
              scoop=-0.45, gap_s=0.1, release=0.07):
    """events: (beat, dur_beats, midi, vel).  Renders one continuous line
    (legato notes glide, detached notes re-attack) and returns a folded track."""
    T = song.N + song.tail
    ev = sorted((song.sample(b, jitter), song.sample(b + d) - 0.012 * SR, m, v) for b, d, m, v in events)
    pitch = np.zeros(T)
    amp = np.zeros(T)
    vibd = np.zeros(T)
    sc = np.zeros(T)
    onset = np.zeros(T)
    gap = gap_s * SR
    for i, (s, e, m, v) in enumerate(ev):
        s = int(s)
        leg_prev = i > 0 and s - ev[i - 1][1] < gap
        nxt = int(ev[i + 1][0]) if i + 1 < len(ev) else None
        leg_next = nxt is not None and nxt - e < gap
        end = min(T, nxt if leg_next else int(e) + ns(release))
        L = end - s
        if L <= 0:
            continue
        t = tvec(L)
        a = v * (0.85 + 0.15 * np.exp(-t / 0.2))
        if leg_prev:
            a *= 1 - 0.4 * np.exp(-t / 0.02)
        else:
            a *= smoothstep(t / 0.025)
            sc[s:end] = scoop * np.exp(-t / 0.045)
        if not leg_next:
            k = int(e) - s
            if 0 < k < L:
                a[k:] *= np.linspace(1, 0, L - k)
        amp[s:end] = a
        pitch[s:end] = m
        vibd[s:end] = vib_depth * smoothstep((t - 0.18) / 0.3)
        onset[s:min(T, s + ns(0.03))] += v
        if nxt is not None and not leg_next:
            pitch[end:nxt] = ev[i + 1][2]
    first = int(ev[0][0])
    pitch[:first] = ev[0][2]
    nz = np.nonzero(amp)[0]
    pitch[nz[-1] + 1:] = ev[-1][2]
    a = math.exp(-1.0 / (porta * SR))
    pitch = sps.lfilter([1 - a], [1, -a], pitch, zi=[a * pitch[0]])[0]
    vib = vibd * np.sin(TAU * vib_rate * np.arange(T) / SR)
    f = mtof(pitch + sc + vib)
    ph = phase_of(f)
    if timbre == "trumpet":  # cup-muted trumpet: bright, nasal, brightness follows the breath
        bright = np.clip(amp, 0, 1) ** 0.8
        x = np.zeros(T)
        for k in range(1, 16):
            w = (1.0 / k) * (0.25 + 0.75 * bright ** (0.15 * k))
            x += w * np.sin(k * ph) * (k * f < 9000)
        x = biquad(x, "peak", 1700, 1.4, 7.0)
        x = hp(x, 350)
        x = amp * x + 0.02 * unit(bp(white(T, song.rng), 1500, 5000)) * np.sqrt(np.abs(amp))
    elif timbre == "harmonica":  # free reed: rich odd+even harmonics, formant body, hand tremolo
        x = np.zeros(T)
        for k, w in enumerate((1.0, 0.9, 0.7, 0.55, 0.4, 0.3, 0.2, 0.14, 0.1, 0.06), 1):
            x += w * np.sin(k * ph) * (k * f < 9000)
        x = biquad(biquad(x, "peak", 1150, 1.2, 6.0), "peak", 2700, 1.5, 4.0)
        trem = 1 - 0.12 * (0.5 + 0.5 * np.sin(TAU * 4.8 * np.arange(T) / SR))
        x = amp * trem * x + 0.03 * unit(bp(white(T, song.rng), 1200, 4500)) * np.sqrt(np.abs(amp))
    elif timbre == "glide":  # soft sine/triangle lead with a chorus copy
        tri = sum(((-1) ** ((k - 1) // 2)) * np.sin(k * ph) / k ** 2 for k in (1, 3, 5, 7))
        ch = np.sin(phase_of(f * 1.004) + 0.7)
        x = amp * (np.sin(ph) + 0.35 * tri + 0.3 * ch)
    else:  # whistle
        x = amp * (np.sin(ph) + 0.12 * np.sin(2 * ph) + 0.035 * np.sin(3 * ph))
    return song.fold(x)


# =============================================================================
# Mixing helpers
# =============================================================================

def brush_swirl(song, rng):
    """Continuous brush circles: band-passed noise swelling every two beats."""
    sw = cfilt(white(song.N, rng), lo=1500, hi=5500)
    ph = (np.arange(song.N) / song.spb) % 2.0 / 2.0
    return sw * (0.25 + 0.75 * np.sin(np.pi * ph) ** 2)


def circ_riser(song, start_beat, beats, lo=400, hi=6000):
    """Filtered-noise swell ending on a beat (wraps across the loop end)."""
    m = int(song.sample(start_beat + beats) - song.sample(start_beat))
    t = np.arange(m) / m
    x = sweep(white(m, song.rng), "bp", lo * (hi / lo) ** t, q=1.2) * t ** 2
    trk = song.track()
    song.place(trk, x, song.sample(start_beat))
    return song.fold(trk)


def lufs_of(st):
    return loudness.integrated(st, circular=True)


def balance_stems(stems, targets, peak_db=-1.2):
    """Scale stems in order so that the cumulative layers hit the target
    loudness (e.g. base alone -21, base+groove -18.5, all -17 LUFS); the
    stems keep their relative timing, so they still layer sample-exactly."""
    names = list(stems)
    out = {}
    acc = None
    for name, tgt in zip(names, targets):
        x = stems[name]
        lo, hi = -30.0, 20.0
        for _ in range(28):
            mid = 0.5 * (lo + hi)
            y = x * dbg(mid) + (acc if acc is not None else 0)
            if lufs_of(y) > tgt:
                hi = mid
            else:
                lo = mid
        g = dbg(0.5 * (lo + hi))
        out[name] = x * g
        acc = out[name] if acc is None else acc + out[name]
    tp = loudness.true_peak_db(acc)
    if tp > peak_db:  # keep the full layered mix under the true-peak ceiling
        trim = dbg(peak_db - tp)
        out = {k: v * trim for k, v in out.items()}
    return out


def master(x, peak_db=-1.2, target=None, circular=True):
    if target is not None:
        x = x * dbg(target - loudness.integrated(x, circular=circular))
    tp = loudness.true_peak_db(x)
    if tp > peak_db:
        x = x * dbg(peak_db - tp)
    return x


# =============================================================================
# MAIN STREET - "Blue Plate Special": Bb major, 120 BPM, swing
# =============================================================================

STREET_A = ["Bb6", "G7b9", "Cm7", "F7", "Bb6 Bb7", "Eb6 Edim7", "Bb6/F G7", "Cm7 F7"]
STREET_A2_END = ["Bb6/F G7", "Cm7 F7", "Bb6", "Bb6"]
STREET_B = ["D7", "D9", "G7", "G9", "C7", "C9", "F7", "Cm7 F7"]
STREET_PROG = STREET_A + STREET_A[:4] + STREET_A2_END + STREET_B + STREET_A

STREET_MEL = [
    # A1 - the motif: a skipping climb F-G-Bb-D that falls back
    "r:.5 F4:.5 G4:.5 Bb4:.5 D5:1 C5:.5 Bb4:.5",
    "D5:1.5 B4:.5 G4:1 r:1",
    "r:.5 G4:.5 Ab4:.5 C5:.5 Eb5:1 D5:.5 C5:.5",
    "A4:1.5 F4:.5 Eb4:1 r:1",
    "r:.5 F4:.5 G4:.5 Bb4:.5 D5:1 F5:1",
    "G5:1 Eb5:.5 C5:.5 Db5:1.5 Bb4:.5",
    "D5:1 F4:.5 Bb4:.5 B4:1 D5:1",
    "C5:1 Eb5:.5 D5:.5 C5:.5 A4:.5 F4:1",
    # A2 - same opening, cadence home
    "r:.5 F4:.5 G4:.5 Bb4:.5 D5:1 C5:.5 Bb4:.5",
    "D5:1 B4:.5 D5:.5 F5:1 r:1",
    "r:.5 G4:.5 Ab4:.5 C5:.5 Eb5:1.5 C5:.5",
    "A4:1 C5:.5 A4:.5 F4:1 r:1",
    "D5:1 F4:.5 Bb4:.5 B4:1 D5:1",
    "C5:1 Eb5:.5 D5:.5 C5:.5 A4:.5 F4:1",
    "Bb4:3 r:1",
    "r:2 F4:.5 A4:.5 C5:.5 Eb5:.5",
    # B - the bridge walks round the dominants
    "F#5:1.5 E5:.5 D5:1 A4:1",
    "C5:1.5 B4:.5 A4:1 F#4:1",
    "r:1 B4:.5 D5:.5 F5:1 G5:1",
    "A5:1.5 G5:.5 F5:1 D5:1",
    "r:1 E5:.5 G5:.5 Bb5:1 G5:1",
    "A5:1 G5:.5 E5:.5 D5:1 C5:1",
    "r:1 A4:.5 C5:.5 Eb5:1 F5:1",
    "G5:1 F5:.5 Eb5:.5 C5:1 A4:1",
    # A3 - motif up the octave at the climax
    "r:.5 F4:.5 G4:.5 Bb4:.5 D5:1 C5:.5 Bb4:.5",
    "D5:1.5 B4:.5 G4:1 r:1",
    "r:.5 G4:.5 Ab4:.5 C5:.5 Eb5:1 D5:.5 C5:.5",
    "A4:1.5 F4:.5 Eb4:1 r:1",
    "r:.5 F5:.5 G5:.5 Bb5:.5 D6:1 C6:.5 Bb5:.5",
    "G5:1.5 Eb5:.5 Db5:1 Bb4:1",
    "D5:1 C5:.5 Bb4:.5 B4:1 G4:1",
    "C5:1 A4:.5 F4:.5 Eb4:1 r:1",
]


def street_set():
    bars = 32
    song = Song2(120, bars, swing=0.64, unit=0.5, seed=120)
    pr = Prog(STREET_PROG, lo=53, hi=72, bass_lo=34, bass_hi=50)
    rng = song.rng
    ir = make_ir(2.0, 1.4, seed=21, bright_hz=6500, dark_hz=2200)

    # ---------------- base: piano comping + two-beat bass + brush swirl + motif hint
    base = Mix(song)
    comp = []
    for sg in pr.segs:
        st, L, v = sg["start"], sg["len"], sg["voicing"]
        b = sg["bar"]
        section_b = 16 <= b < 24
        if section_b:  # bridge: sustained, gently re-struck
            comp += [(st, L - 0.15, v, 0.42)]
            if L == 4:
                comp += [(st + 2.5, 1.3, v[1:], 0.3)]
        elif L == 4:
            pats = [[(0, 0.7, 0.55), (1.5, 0.45, 0.48)], [(0, 1.4, 0.5), (2.5, 0.45, 0.45)],
                    [(0.5, 0.45, 0.45), (1.5, 0.45, 0.5), (3, 0.8, 0.4)], [(0, 0.7, 0.55), (1.5, 0.45, 0.48), (3.5, 0.4, 0.4)]]
            for o, d, vel in pats[int(rng.integers(len(pats)))]:
                comp.append((st + o, d, v, vel))
        else:
            comp += [(st, 0.7, v, 0.52), (st + 1.5, 0.4, v, 0.45)]
    piano = song.notes(inst_piano, comp, jitter=7, strum=0.012)
    base.add(piano, -19, pan=0.12, send=0.18)
    bass2 = []
    for sg in pr.segs:
        st, L, r = sg["start"], sg["len"], sg["bass"]
        bass2.append((st, 0.95, r, 0.85))
        if L == 4:
            fifth = r + 7 if r + 7 <= 50 else r - 5
            bass2.append((st + 2, 0.95, fifth, 0.72))
    base.add(song.notes(inst_softbass, bass2, jitter=4), -20, pan=0.0, send=0.03)
    base.add(brush_swirl(song, rng), -40, pan=-0.15, send=0.1)
    hint = [e for e in parse_melody(STREET_MEL, vel=0.55) if e[0] < 8 or 96 <= e[0] < 104]
    vib = song.notes(inst_vibes, [(b, d * 1.3, m + 12, v) for b, d, m, v in hint], jitter=6)
    base.add(vib, -27, pan=-0.35, send=0.3)

    # ---------------- groove: walking passing tones, guitar chunks, swing kit
    groove = Mix(song)
    walk = []
    for bar in range(bars):
        for beat in (1, 3):
            pos = bar * 4 + beat
            sg = pr.at(pos)
            nxt = pr.at(pos + 1)
            prev_root = pr.at(pos - 1)["bass"]
            if nxt is not sg:  # approach the next chord chromatically (from above or below)
                m = nxt["bass"] + (1 if rng.random() < 0.5 else -1)
            else:
                m = pr.tone(sg, 1 if beat == 1 else 2, prev_root + 3)
            walk.append((pos, 0.9, int(np.clip(m, 33, 52)), 0.7))
    groove.add(song.notes(inst_bass, walk, jitter=4), -21, pan=0.0, send=0.03)
    chunks = []
    for bar in range(bars):
        for beat in range(4):
            sg = pr.at(bar * 4 + beat)
            v = sg["voicing"]
            chunks.append((bar * 4 + beat, 0.32, v[:2], 0.55 if beat % 2 else 0.62))
    groove.add(song.notes(inst_comp, chunks, jitter=5, strum=0.01), -30, pan=-0.4, send=0.12)
    ride, kick, snare, hat = [], [], [], []
    for bar in range(bars):
        b0 = bar * 4
        sec_b = 16 <= bar < 24
        ride += [(b0 + o, v) for o, v in ((0, 0.55), (1, 0.7), (1.5, 0.4), (2, 0.55), (3, 0.7), (3.5, 0.4))]
        kick += [(b0 + k, 0.32) for k in range(4)] + ([(b0 + 3.5, 0.5)] if bar % 4 == 3 else [])
        hat += [(b0 + 1, 0.5), (b0 + 3, 0.5)]
        snare += [(b0 + 1, 0.45 if not sec_b else 0.35), (b0 + 3, 0.5)]
        for o in (0.5, 1.5, 2.5, 3.5):
            if rng.random() < 0.28:
                snare.append((b0 + o, rng.uniform(0.12, 0.22)))
        if bar % 8 == 7:  # fill into the next section
            snare += [(b0 + 2.5, 0.4), (b0 + 3, 0.55), (b0 + 3.333, 0.45), (b0 + 3.667, 0.6)]
    groove.add(song.hits(lambda v, r: drum_ride(v, r), ride, jitter=3), -33, pan=0.35, send=0.12)
    groove.add(song.hits(drum_kick, kick, jitter=3), -26, pan=0.0, send=0.04)
    groove.add(song.hits(drum_brush, snare, jitter=4), -27, pan=-0.1, send=0.18)
    groove.add(song.hits(lambda v, r: drum_hat(v, r, 0.025), hat, jitter=3), -38, pan=0.25, send=0.08)

    # ---------------- rush: muted trumpet lead, sax-section pushes, crash and toms
    rush = Mix(song)
    lead = lead_line(song, parse_melody(STREET_MEL, vel=0.85), "trumpet", jitter=6, porta=0.012,
                     vib_rate=5.6, vib_depth=0.15, scoop=-0.6)
    lead = rush.add(lead, -19, pan=0.05, send=0.22)
    rush.add_stereo(pingpong(lead, int(round(song.spb * 1.5)), fb=0.25, taps=3), gain=0.12, send=0.1)
    horns = []
    for bar in range(bars):
        b0 = bar * 4
        if bar % 4 == 3:
            nv = pr.at(b0 + 4)["voicing"]
            horns += [(b0 + 3.5, 0.9, [m + 12 for m in nv[:3]] + [nv[0]], 0.75)]
        if bar % 8 == 1:
            v = pr.at(b0 + 2.5)["voicing"]
            horns += [(b0 + 2.5, 0.4, v, 0.6), (b0 + 3.5, 0.4, v, 0.65)]
        if 16 <= bar < 24 and bar % 2 == 0:
            v = pr.at(b0)["voicing"]
            horns += [(b0, 3.5, v, 0.38)]
    rush.add(song.notes(inst_brass, horns, jitter=5, strum=0.008), -25, pan=-0.25, send=0.25)
    crash = [(0, 0.7), (64, 0.6), (96, 0.6)]
    rush.add(song.hits(drum_crash, crash, jitter=2), -31, pan=0.4, send=0.15)
    toms = song.track()
    for bar in (15, 31):
        for k, (o, f) in enumerate(((2.0, 170), (2.5, 150), (3.0, 130), (3.5, 110))):
            song.place(toms, drum_tom(f, 0.7, rng), song.sample(bar * 4 + o, 3))
    rush.add(song.fold(toms), -27, pan=-0.2, send=0.18)
    hat8 = [(b * 0.5, 0.45 if b % 2 else 0.3) for b in range(bars * 8)]
    rush.add(song.hits(lambda v, r: drum_hat(v, r, 0.03), hat8, jitter=2), -37, pan=0.3, send=0.08)

    stems = {k: m.render(ir) for k, m in (("base", base), ("groove", groove), ("rush", rush))}
    return song, balance_stems(stems, (-21.0, -18.5, -17.0))


# =============================================================================
# DINING CAR EXPRESS - "Clickety Supper": A minor, 112 BPM, 16th shuffle
# =============================================================================

TRAIN_PROG = (["Am", "Am", "G", "G", "F", "F", "E7", "E7"] +
              ["Am", "C", "G", "D/F#", "F", "C/E", "Dm7", "E7sus E7"] +
              ["Fmaj7", "G", "Em7", "Am", "Dm7", "G", "Cmaj7", "E7"] +
              ["Am", "Am", "G", "G", "F", "F", "E7", "E7"])

TRAIN_MEL = [
    # A1 - the motif: a repeated-note 'whistle' pickup and a leap of a fourth
    "E5:.75 E5:.25 A5:1 G5:.5 E5:.5 D5:1",
    "C5:.5 D5:.5 E5:1 r:2",
    "D5:.75 D5:.25 G5:1 F5:.5 D5:.5 B4:1",
    "A4:.5 B4:.5 D5:1 r:2",
    "C5:.75 C5:.25 F5:1 E5:.5 C5:.5 A4:1",
    "G4:.5 A4:.5 C5:1 r:1 E5:.5 F5:.5",
    "G#5:1.5 F5:.5 E5:1 D5:1",
    "B4:1 G#4:1 E4:1 r:1",
    # A2
    "E5:.75 E5:.25 A5:1 G5:.5 E5:.5 D5:1",
    "E5:.5 G5:.5 C6:1 r:2",
    "B5:.75 A5:.25 G5:1 D5:.5 E5:.5 F#5:1",
    "A5:1 F#5:1 D5:1 r:1",
    "C6:.75 A5:.25 F5:1 E5:.5 F5:.5 A5:1",
    "G5:1 E5:1 C5:1 r:1",
    "F5:.5 E5:.5 D5:.5 C5:.5 D5:1 F5:1",
    "E5:2 G#4:1 B4:1",
    # B - long lines over the relative major
    "A5:1.5 G5:.5 E5:1 C5:1",
    "B5:1.5 A5:.5 G5:1 D5:1",
    "G5:1 E5:.5 G5:.5 B5:2",
    "C6:1 B5:.5 A5:.5 E5:2",
    "F5:1.5 E5:.5 D5:1 A4:1",
    "B4:1 D5:.5 G5:.5 F5:2",
    "E5:1 G5:.5 B5:.5 C6:2",
    "B5:1 G#5:1 E5:1 D5:1",
    # A3 - motif, then the line climbs into the turnaround
    "E5:.75 E5:.25 A5:1 G5:.5 E5:.5 D5:1",
    "C5:.5 D5:.5 E5:1 r:1 A5:.5 B5:.5",
    "D6:.75 D6:.25 B5:1 G5:.5 F5:.5 D5:1",
    "B4:.5 D5:.5 G5:1 r:2",
    "C6:.75 C6:.25 A5:1 F5:.5 E5:.5 C5:1",
    "A4:.5 C5:.5 F5:1 r:1 E5:.5 F5:.5",
    "G#5:1 B5:1 D6:1 B5:1",
    "G#5:1.5 E5:.5 D5:1 B4:1",
]


def train_set():
    bars = 32
    song = Song2(112, bars, swing=0.57, unit=0.25, seed=112)
    pr = Prog(TRAIN_PROG, lo=52, hi=71, bass_lo=33, bass_hi=50)
    rng = song.rng
    ir = make_ir(1.5, 1.0, seed=31, bright_hz=6000, dark_hz=2000, predelay=0.008)

    # ---------------- base: fingerpicked guitar (thumb on 1 & 3, fingers between),
    # pump-organ bed, and a soft brush chug so the train is always moving
    base = Mix(song)
    pick = []
    for bar in range(bars):
        for e8 in range(8):
            pos = bar * 4 + e8 * 0.5
            sg = pr.at(pos)
            v = sg["voicing"]
            if e8 % 4 == 0:
                m, vel = sg["bass"] + 12, 0.75
            elif e8 % 4 == 2:
                m, vel = (sg["bass"] + 19 if sg["bass"] + 19 <= 64 else sg["bass"] + 7), 0.65
            else:
                m, vel = v[(e8 // 2 + bar) % len(v)] + (12 if e8 % 2 else 0), 0.5
            pick.append((pos, 0.9 if e8 % 2 == 0 else 0.45, m, vel))
    base.add(song.notes(inst_guitar, pick, jitter=5), -19, pan=-0.2, send=0.15)
    organ = [(sg["start"], sg["len"] - 0.1, sg["voicing"], 0.4) for sg in pr.segs]
    base.add(song.notes(inst_reed_pad, organ, jitter=4), -29, pan=0.25, send=0.25)
    soft_chug = [(k * 0.25, (0.45, 0.18, 0.3, 0.18)[k % 4]) for k in range(bars * 16)]
    base.add(song.hits(drum_chug, soft_chug, jitter=2, vel_jit=0.1), -36, pan=0.1, send=0.05)

    # ---------------- groove: boom-chick bass, the full chug, kick, rail 'clacks'
    groove = Mix(song)
    boom = []
    for bar in range(bars):
        for beat in range(4):
            pos = bar * 4 + beat
            sg = pr.at(pos)
            if beat % 2 == 0:
                m = sg["bass"] if beat == 0 else (sg["bass"] + 7 if sg["bass"] + 7 <= 50 else sg["bass"] - 5)
                boom.append((pos, 0.6, m, 0.85))
        if bar % 4 == 3:  # walk up into the next phrase
            nb = pr.at(bar * 4 + 4)["bass"]
            boom += [(bar * 4 + 3, 0.4, nb - 3, 0.6), (bar * 4 + 3.5, 0.4, nb - 1, 0.65)]
    groove.add(song.notes(inst_bass, boom, jitter=3), -20, pan=0.0, send=0.03)
    chug = []
    for k in range(bars * 16):
        acc = (0.9, 0.35, 0.6, 0.35)[k % 4]
        if (k // 4) % 2 == 1 and k % 4 == 0:
            acc = 1.0  # backbeat on 2 and 4
        chug.append((k * 0.25, acc))
    groove.add(song.hits(drum_chug, chug, jitter=2, vel_jit=0.08), -27, pan=-0.05, send=0.08)
    kick = [(bar * 4 + b, 0.8 if b == 0 else 0.6) for bar in range(bars) for b in (0, 2)]
    groove.add(song.hits(drum_kick, kick, jitter=2), -24, pan=0.0, send=0.03)
    clack = []
    for bar in range(0, bars, 2):
        clack += [(bar * 4 + 7.5, 0.7), (bar * 4 + 7.75, 0.55)]
    groove.add(song.hits(drum_rim, clack, jitter=2), -33, pan=0.35, send=0.12)
    groove.add(song.hits(drum_snare, [(bar * 4 + b, 0.55) for bar in range(bars) for b in (1, 3)], jitter=3),
               -31, pan=-0.1, send=0.15)

    # ---------------- rush: harmonica lead, banjo rolls, whistle chords, tambourine
    rush = Mix(song)
    lead = lead_line(song, parse_melody(TRAIN_MEL, vel=0.85), "harmonica", jitter=5, porta=0.015,
                     vib_rate=5.0, vib_depth=0.12, scoop=-0.8)
    rush.add(lead, -19, pan=0.08, send=0.18)
    roll = []
    for bar in range(bars):
        if bar % 8 in (2, 3, 6) or 16 <= bar < 24:
            sg = pr.at(bar * 4)
            tones = sorted(sg["voicing"])
            for k in range(16):
                m = tones[(k * 2 + bar) % len(tones)] + 12
                roll.append((bar * 4 + k * 0.25, 0.22, m, 0.5 + 0.2 * (k % 4 == 0)))
    rush.add(song.notes(inst_banjo, roll, jitter=3), -29, pan=0.45, send=0.12)
    whistle = []
    for bar in (0, 8, 24):
        whistle.append((bar * 4, 1.0, 76, 0.7))
        whistle.append((bar * 4 + 1.0, 0.75, 81, 0.75))
    w1 = lead_line(song, whistle, "whistle", jitter=2, porta=0.03, vib_depth=0.05, scoop=-1.2)
    w2 = lead_line(song, [(b, d, m - 4, v) for b, d, m, v in whistle], "whistle", jitter=2, porta=0.03,
                   vib_depth=0.05, scoop=-1.2)
    rush.add(w1 + 0.8 * w2, -27, pan=-0.3, send=0.4)
    tamb = [(k * 0.25, (0.25, 0.4, 0.3, 0.55)[k % 4]) for k in range(bars * 16)]
    rush.add(song.hits(drum_tamb, tamb, jitter=2), -36, pan=-0.4, send=0.1)
    rush.add(song.hits(drum_crash, [(0, 0.6), (64, 0.55)], jitter=2), -32, pan=0.4, send=0.15)

    stems = {k: m.render(ir) for k, m in (("base", base), ("groove", groove), ("rush", rush))}
    return song, balance_stems(stems, (-21.0, -18.5, -17.0))


# =============================================================================
# ORBITAL GALLEY - "Low Orbit Lunch": D lydian, 96 BPM, straight
# =============================================================================

SPACE_PROG = (["Dmaj9", "Dmaj9", "E/D", "E/D", "Bm9", "Bm9", "Gmaj9#11", "A11"] +
              ["Dmaj9", "Dmaj9", "E/D", "E/D", "F#m7", "Bm9", "Gmaj9", "A11"] +
              ["Gmaj7", "A/G", "F#m7", "Bm7", "Em9", "A13sus", "Fmaj7", "A7sus"] +
              ["Dmaj9", "Dmaj9", "E/D", "E/D", "Bm9", "Bm9", "Gmaj9#11", "A11"])

SPACE_MEL = [
    # A1 - the motif: a falling A-F#-E-D, then the lydian G# answer
    "A5:1.5 F#5:.5 E5:1 D5:1",
    "E5:3 r:1",
    "B5:1.5 G#5:.5 F#5:1 E5:1",
    "F#5:3 r:1",
    "D6:1.5 C#6:.5 B5:1 F#5:1",
    "A5:2 E5:1 F#5:1",
    "C#6:1.5 B5:.5 A5:1 F#5:1",
    "E5:2 D5:.5 E5:.5 r:1",
    # A2
    "A5:1.5 F#5:.5 E5:1 D5:1",
    "E5:1.5 F#5:.5 A5:2",
    "B5:1.5 G#5:.5 F#5:1 E5:1",
    "D6:2 C#6:1 r:1",
    "C#6:1.5 A5:.5 E5:1 F#5:1",
    "D6:1.5 C#6:.5 B5:1 F#5:1",
    "A5:1.5 B5:.5 F#5:2",
    "E5:2 r:2",
    # B - slower, floating
    "B5:3 A5:1",
    "C#6:3 B5:1",
    "A5:2 F#5:1 E5:1",
    "D5:3 r:1",
    "G5:1.5 F#5:.5 E5:1 B4:1",
    "C#5:2 E5:2",
    "A5:1.5 G5:.5 E5:1 C5:1",
    "E5:2 D5:.5 E5:.5 G5:1",
    # A3
    "A5:1.5 F#5:.5 E5:1 D5:1",
    "E5:3 r:1",
    "B5:1.5 G#5:.5 F#5:1 E5:1",
    "F#5:3 r:1",
    "D6:1.5 C#6:.5 B5:1 F#5:1",
    "A5:2 E5:1 F#5:1",
    "C#6:1.5 D6:.5 E6:1 C#6:1",
    "A5:2 B5:1 r:1",
]


def space_set():
    bars = 32
    song = Song2(96, bars, swing=0.5, seed=96)
    pr = Prog(SPACE_PROG, lo=54, hi=74, bass_lo=31, bass_hi=47)
    rng = song.rng
    ir = make_ir(4.5, 3.6, seed=41, bright_hz=8000, dark_hz=2500, predelay=0.03)

    # ---------------- base: wide pad, slow bell arpeggio with ping-pong delay, sub bass
    base = Mix(song)
    pad_ev = [(sg["start"], sg["len"] + 0.2, sg["voicing"], 0.6) for sg in pr.segs]
    pad = song.notes(lambda f, d, v, r: inst_pad(f, d, v, r, cutoff=2200, attack=0.9, release=2.0), pad_ev,
                     jitter=2, strum=0.03)
    pad = pad * (1 - 0.15 * (0.5 + 0.5 * song.lfo(1 / 8)))
    base.add(pad, -20, pan=0.0, send=0.35, autopan=0.4 * song.lfo(1 / 16))
    arp = []
    for bar in range(bars):
        sg = pr.at(bar * 4)
        tones = sorted(sg["voicing"]) + [sorted(sg["voicing"])[1] + 12]
        order = (0, 2, 1, 3, 4, 3, 2, 1)
        for k in range(8):
            arp.append((bar * 4 + k * 0.5, 0.4, tones[order[k] % len(tones)] + 12, 0.5 if k % 2 else 0.62))
    bells = song.notes(inst_bell, arp, jitter=3)
    bells = base.add(bells, -25, pan=0.2, send=0.4)
    base.add_stereo(pingpong(bells, int(round(song.spb * 0.75)), fb=0.4, taps=5), gain=0.35, send=0.3)
    sub = [(sg["start"], sg["len"] - 0.1, sg["bass"], 0.8) for sg in pr.segs]
    base.add(song.notes(inst_sub, sub, jitter=1), -21, pan=0.0, send=0.0)

    # ---------------- groove: soft electronic kit, pulsing synth bass, 16th arp
    groove = Mix(song)
    kick, clap, hats, shk = [], [], [], []
    for bar in range(bars):
        b0 = bar * 4
        kick += [(b0, 0.9), (b0 + 2.5, 0.6)] + ([(b0 + 1.75, 0.4)] if bar % 2 else [])
        clap += [(b0 + 1, 0.7), (b0 + 3, 0.75)]
        hats += [(b0 + k * 0.25, (0.5, 0.2, 0.35, 0.22)[k % 4]) for k in range(16)]
    groove.add(song.hits(drum_kick_synth, kick, jitter=1.5), -22, pan=0.0, send=0.04)
    groove.add(song.hits(drum_clap, clap, jitter=2), -30, pan=0.05, send=0.35)
    groove.add(song.hits(lambda v, r: drum_hat(v, r, 0.02), hats, jitter=1.5), -36, pan=0.3, send=0.1)
    pulse = []
    for bar in range(bars):
        for e8 in range(8):
            pos = bar * 4 + e8 * 0.5
            sg = pr.at(pos)
            m = sg["bass"] + (12 if e8 in (3, 7) else 0)
            pulse.append((pos, 0.38, m, 0.8 if e8 % 2 == 0 else 0.6))
    groove.add(song.notes(inst_synth_bass, pulse, jitter=1.5), -21, pan=0.0, send=0.02)
    seq = []
    for bar in range(bars):
        sg = pr.at(bar * 4)
        tones = sorted(sg["voicing"])
        for k in range(16):
            m = tones[(k * 3) % len(tones)] + (12 if k % 8 >= 4 else 0)
            seq.append((bar * 4 + k * 0.25, 0.2, m, 0.35 + 0.25 * (k % 4 == 0)))
    arp16 = song.notes(inst_arp, seq, jitter=1)
    arp16 = arp16 * (0.55 + 0.45 * (0.5 + 0.5 * song.lfo(1 / 16)))
    groove.add(arp16, -29, pan=-0.35, send=0.25)

    # ---------------- rush: glide lead with echo, sparkle bells, risers, open hats
    rush = Mix(song)
    lead = lead_line(song, parse_melody(SPACE_MEL, vel=0.85), "glide", jitter=3, porta=0.045,
                     vib_rate=4.8, vib_depth=0.22, scoop=-0.3, release=0.25)
    lead = rush.add(lead, -19, pan=0.0, send=0.35)
    rush.add_stereo(pingpong(lead, int(round(song.spb * 0.75)), fb=0.38, taps=5), gain=0.3, send=0.25)
    spark = []
    for bar in range(bars):
        if bar % 2 == 1:
            sg = pr.at(bar * 4 + 2)
            for k, m in enumerate(sorted(sg["voicing"])[::-1]):
                spark.append((bar * 4 + 2 + k * 0.25, 0.3, m + 24, 0.45))
    rush.add(song.notes(inst_bell, spark, jitter=2), -30, pan=-0.4, send=0.5)
    rush.add(circ_riser(song, 7 * 4, 4) + circ_riser(song, 23 * 4, 4) + circ_riser(song, 31 * 4, 4),
             -33, pan=0.0, send=0.4)
    oh = [(bar * 4 + b + 0.5, 0.4) for bar in range(bars) for b in range(4)]
    rush.add(song.hits(drum_hat_open, oh, jitter=1.5), -37, pan=-0.25, send=0.15)

    stems = {k: m.render(ir) for k, m in (("base", base), ("groove", groove), ("rush", rush))}
    return song, balance_stems(stems, (-21.5, -18.5, -17.0))


# =============================================================================
# Title, evening, results
# =============================================================================

def title_theme():
    """Title: the Main Street tune by the full band, A - bridge - A (24 bars)."""
    bars = 24
    song = Song2(124, bars, swing=0.64, seed=124)
    prog = STREET_A + STREET_B + STREET_A
    pr = Prog(prog, lo=53, hi=72, bass_lo=34, bass_hi=50)
    mel = STREET_MEL[:8] + STREET_MEL[16:24] + STREET_MEL[24:32]
    rng = song.rng
    ir = make_ir(2.2, 1.6, seed=51)
    mix = Mix(song)
    comp = []
    for sg in pr.segs:
        st, L, v = sg["start"], sg["len"], sg["voicing"]
        comp += [(st, 0.7, v, 0.55), (st + 1.5, 0.45, v, 0.5)] if L == 4 else [(st, 0.7, v, 0.52)]
    mix.add(song.notes(inst_piano, comp, jitter=6, strum=0.01), -20, pan=0.15, send=0.18)
    walk = []
    for bar in range(bars):
        for beat in range(4):
            pos = bar * 4 + beat
            sg = pr.at(pos)
            nxt = pr.at(pos + 1)
            if beat == 0 or sg["start"] == pos:
                m = sg["bass"]
            elif nxt is not sg:
                m = nxt["bass"] + (1 if rng.random() < 0.5 else -1)
            else:
                m = pr.tone(sg, beat % 3, sg["bass"] + 4)
            walk.append((pos, 0.9, int(np.clip(m, 33, 52)), 0.8 if beat % 2 == 0 else 0.7))
    mix.add(song.notes(inst_bass, walk, jitter=4), -20, pan=0.0, send=0.03)
    lead = lead_line(song, parse_melody(mel, vel=0.85), "trumpet", porta=0.012, vib_depth=0.15, scoop=-0.6)
    mix.add(lead, -18, pan=0.0, send=0.22)
    gl = song.track()
    for b, d, m, v in parse_melody(mel, vel=0.6):
        if b >= 64:
            song.place(gl, glock(ns(1.0), mtof(m + 12), decay=0.35, vel=0.7) * v, song.sample(b, 4))
    mix.add(song.fold(gl), -30, pan=0.35, send=0.35)
    horns = []
    for bar in range(bars):
        if bar % 4 == 3:
            nv = pr.at(bar * 4 + 4)["voicing"]
            horns.append((bar * 4 + 3.5, 0.9, [m + 12 for m in nv[:3]], 0.75))
    mix.add(song.notes(inst_brass, horns, jitter=4), -25, pan=-0.25, send=0.25)
    ride, kick, snare = [], [], []
    for bar in range(bars):
        b0 = bar * 4
        ride += [(b0 + o, v) for o, v in ((0, 0.55), (1, 0.7), (1.5, 0.4), (2, 0.55), (3, 0.7), (3.5, 0.4))]
        kick += [(b0 + k, 0.35) for k in range(4)]
        snare += [(b0 + 1, 0.45), (b0 + 3, 0.5)]
        if bar % 8 == 7:
            snare += [(b0 + 3, 0.55), (b0 + 3.333, 0.45), (b0 + 3.667, 0.6)]
    mix.add(song.hits(drum_ride, ride), -33, pan=0.35, send=0.12)
    mix.add(song.hits(drum_kick, kick), -27, pan=0.0, send=0.04)
    mix.add(song.hits(drum_brush, snare), -27, pan=-0.1, send=0.18)
    return song, master(mix.render(ir), target=-17.0)


EVENING_PROG = ["Ebmaj9", "Cm9", "Abmaj9", "Bb9sus", "Ebmaj9", "Gm7", "Abmaj9", "Abm6",
                "Gm7", "Cm9", "Fm9", "Bb9sus", "Ebmaj9", "Cm9", "Fm9", "Bb9sus Bb7"]
EVENING_MEL = [  # the Main Street motif, slowed and stretched, in Eb
    "r:1 Bb4:.5 C5:.5 Eb5:1.5 G5:.5", "F5:2 Eb5:1 r:1", "r:1 C5:.5 Eb5:.5 G5:1.5 F5:.5",
    "Eb5:2 r:2", "r:1 Bb4:.5 C5:.5 Eb5:1 Bb5:1", "G5:3 r:1", "r:1 Ab5:.5 G5:.5 Eb5:1 C5:1",
    "Cb5:2 Bb4:2", "r:1 F5:.5 G5:.5 Bb5:1 D5:1", "Eb5:3 r:1", "r:1 Ab4:.5 C5:.5 Eb5:1.5 G5:.5",
    "F5:3 r:1", "r:1 Bb4:.5 C5:.5 Eb5:1.5 G5:.5", "Bb5:2 G5:1 r:1", "Ab5:1.5 G5:.5 F5:1 C5:1",
    "D5:2 r:2",
]


def evening_theme():
    """Evening planning: 76 BPM, Eb major, lo-fi tine piano, vibes, brushes."""
    bars = 16
    song = Song2(76, bars, swing=0.6, seed=76)
    pr = Prog(EVENING_PROG, lo=55, hi=74, bass_lo=34, bass_hi=50)
    ir = make_ir(2.8, 2.0, seed=61, bright_hz=5000, dark_hz=1500)
    mix = Mix(song)
    ep = []
    for sg in pr.segs:
        st, L, v = sg["start"], sg["len"], sg["voicing"]
        ep.append((st, L - 0.2, v, 0.5))
        if L == 4 and sg["bar"] % 2:
            ep.append((st + 2.5, 1.3, v[1:], 0.32))
    mix.add(cfilt(song.notes(inst_epiano, ep, jitter=10, strum=0.025), hi=3600), -19, pan=0.0, send=0.25,
            autopan=0.25 * song.lfo(1 / 4))
    mel = song.notes(inst_vibes, [(b, d * 1.3, m, v) for b, d, m, v in parse_melody(EVENING_MEL, vel=0.55)], jitter=9)
    mix.add(cfilt(mel * (1 - 0.25 * (0.5 + 0.5 * song.lfo(2))), hi=5000), -22, pan=-0.2, send=0.35)
    bass = []
    for sg in pr.segs:
        st, L, r = sg["start"], sg["len"], sg["bass"]
        bass.append((st, min(L, 2) - 0.2, r, 0.8))
        if L == 4:
            bass.append((st + 2.5, 1.2, r + 7 if r + 7 <= 50 else r - 5, 0.55))
    mix.add(song.notes(inst_softbass, bass, jitter=6), -20, pan=0.0, send=0.03)
    kick, snare, hats = [], [], []
    for bar in range(bars):
        b0 = bar * 4
        kick += [(b0, 0.8), (b0 + 2.5, 0.55)]
        snare += [(b0 + 1, 0.55), (b0 + 3, 0.6)]
        hats += [(b0 + h * 0.5, (0.4, 0.22)[h % 2]) for h in range(8)]
    drums = sum(trk * dbg(lvl) / active_rms(trk) for trk, lvl in (
        (song.hits(drum_kick, kick), -22), (song.hits(drum_brush, snare), -26),
        (song.hits(lambda v, r: drum_hat(v, r, 0.03), hats), -36)))
    mix.add(np.tanh(1.6 * drums / np.max(np.abs(drums))), -24, pan=0.0, send=0.08)
    crk = np.zeros(song.N)
    rng = song.rng
    for _ in range(int(song.N / SR * 8)):
        add_at(crk, crackle(rng, 800, 4000, tau=(0.0003, 0.0012)) * rng.exponential(0.5), rng.integers(song.N), wrap=True)
    mix.add(cfilt(crk, hi=6000), -44, pan=0.0)
    out = mix.render(ir)
    n = np.arange(song.N)
    pos = n + 0.0012 * SR * np.sin(TAU * bars * n / song.N)  # tape wobble, whole cycles per loop
    out = np.array([np.interp(pos, n, ch, period=song.N) for ch in out])
    return song, master(cfilt(out, hi=8000), target=-19.0)


RESULTS_PROG = ["Fmaj7", "Dm7", "Gm7", "C9", "Am7", "Dm7", "Gm7", "C7sus C7",
                "Fmaj7", "F7", "Bbmaj7", "Bbm6", "Am7", "D7b9", "Gm7 C9", "Fmaj7 C7sus"]


def results_theme():
    """Results: 100 BPM, F major, light and pleased with itself (16 bars)."""
    bars = 16
    song = Song2(100, bars, swing=0.6, seed=100)
    pr = Prog(RESULTS_PROG, lo=55, hi=72, bass_lo=34, bass_hi=50)
    ir = make_ir(2.0, 1.5, seed=71)
    rng = song.rng
    mix = Mix(song)
    comp = [(sg["start"], 1.4, sg["voicing"], 0.5) for sg in pr.segs] + \
           [(sg["start"] + 2, 1.4, sg["voicing"][1:], 0.4) for sg in pr.segs if sg["len"] == 4]
    mix.add(song.notes(inst_epiano, comp, jitter=6, strum=0.01), -20, pan=0.1, send=0.2)
    plucks = []
    for bar in range(bars):
        sg = pr.at(bar * 4)
        tones = sorted(sg["voicing"])
        for k, o in enumerate((0.5, 1.5, 2.5, 3.0, 3.5)):
            plucks.append((bar * 4 + o, 0.3, tones[(k + bar) % len(tones)] + 12, 0.55))
    mix.add(song.notes(inst_comp, plucks, jitter=4), -27, pan=-0.35, send=0.2)
    mel = ["A5:1 G5:.5 F5:.5 C5:1 F5:1", "A5:2 r:2", "Bb5:1 A5:.5 G5:.5 D5:1 G5:1", "E5:2 r:2",
           "C6:1 B5:.5 A5:.5 E5:1 A5:1", "F5:2 r:2", "D5:.5 F5:.5 A5:.5 C6:.5 Bb5:1 G5:1", "F5:1 E5:1 r:2",
           "A5:1 G5:.5 F5:.5 C5:1 F5:1", "Eb5:2 r:2", "D5:1 F5:.5 A5:.5 D6:1 C6:1", "Db6:2 r:2",
           "C6:1 B5:.5 A5:.5 E5:1 C5:1", "F#5:1 A5:1 C6:1 r:1", "Bb5:1 A5:.5 G5:.5 E5:1 G5:1", "F5:2 r:2"]
    gl = song.notes(inst_vibes, parse_melody(mel, vel=0.6), jitter=4)
    mix.add(gl, -22, pan=0.25, send=0.3)
    bass = []
    for sg in pr.segs:
        bass += [(sg["start"], 0.9, sg["bass"], 0.8)]
        if sg["len"] == 4:
            bass += [(sg["start"] + 2, 0.9, sg["bass"] + 7 if sg["bass"] + 7 <= 50 else sg["bass"] - 5, 0.65)]
    mix.add(song.notes(inst_bass, bass, jitter=3), -21, pan=0.0, send=0.03)
    mix.add(song.hits(drum_brush, [(bar * 4 + b, 0.45) for bar in range(bars) for b in (1, 3)]), -29, send=0.15)
    mix.add(song.hits(drum_shaker, [(k * 0.5, 0.3 + 0.2 * (k % 2)) for k in range(bars * 8)]), -37, pan=-0.3)
    mix.add(song.hits(drum_kick, [(bar * 4 + b, 0.5) for bar in range(bars) for b in (0, 2)]), -27)
    del rng
    return song, master(mix.render(ir), target=-18.0)


# =============================================================================
# One-shot stings (not loops)
# =============================================================================

def _oneshot_song(bpm, beats, seed):
    s = Song2(bpm, 1, seed=seed, tail=1.0)
    s.N = int(round(beats * s.spb))
    s.beats = beats
    return s


def _lin_notes(song, inst, events, total, jitter=3.0, strum=0.01):
    trk = np.zeros(total)
    for beat, dur, mids, vel in events:
        mids = [mids] if np.ndim(mids) == 0 else list(mids)
        p0 = song.sample(beat, jitter)
        d = song.secs(beat, dur)
        for j, m in enumerate(sorted(mids)):
            add_at(trk, inst(mtof(m), d, vel, song.rng), p0 + j * strum * SR)
    return trk


def sting(kind):
    if kind == "closing":  # 'that's a wrap': motif fragment falling, IV - iv - I, slowing
        song = _oneshot_song(96, 10, 901)
        total = song.N + ns(3.0)
        ev_mel = [(0, 0.5, 74, 0.6), (0.5, 0.5, 72, 0.55), (1, 0.5, 70, 0.55), (1.5, 1.5, 67, 0.6),
                  (3.2, 0.6, 69, 0.5), (4, 0.75, 65, 0.5), (5.2, 3.5, 70, 0.55)]
        chords = [(0, 3, [63, 67, 70, 74], 0.5), (3.2, 2.0, [63, 66, 70, 72], 0.45), (5.2, 4.5, [62, 65, 69, 70, 74], 0.5)]
        bass = [(0, 3, 39, 0.7), (3.2, 2.0, 39, 0.6), (5.2, 4.5, 34, 0.75)]
        parts = [(_lin_notes(song, inst_vibes, ev_mel, total), -18, -0.2, 0.35),
                 (_lin_notes(song, inst_piano, chords, total, strum=0.03), -19, 0.15, 0.25),
                 (_lin_notes(song, inst_softbass, bass, total), -21, 0.0, 0.05)]
        ir = make_ir(2.5, 1.8, seed=81)
        target = -18.0
    elif kind == "milestone":  # brass fanfare on the motif, then a big Bb9 with a cymbal swell
        song = _oneshot_song(132, 8, 902)
        total = song.N + ns(2.5)
        fan = [(0, 0.33, 65, 0.8), (0.33, 0.33, 67, 0.8), (0.67, 0.33, 70, 0.85), (1, 1, 74, 0.9),
               (2, 0.5, 72, 0.85), (2.5, 0.5, 74, 0.85), (3, 4.5, 77, 0.95)]
        chords = [(1, 0.9, [58, 62, 65], 0.7), (3, 4.5, [58, 62, 65, 69, 72], 0.85)]
        parts = [(_lin_notes(song, inst_brass, fan, total), -16, 0.0, 0.25),
                 (_lin_notes(song, inst_brass, chords, total, strum=0.006), -19, -0.25, 0.3),
                 (_lin_notes(song, lambda f, d, v, r: glock(ns(d + 1.5), f, 0.6, v) * v,
                             [(3 + 0.12 * i, 1.0, m, 0.6) for i, m in enumerate((82, 86, 89, 94))], total), -26, 0.3, 0.4),
                 (_lin_notes(song, inst_softbass, [(3, 4.5, 34, 0.9)], total), -21, 0.0, 0.0)]
        cr = np.zeros(total)
        add_at(cr, drum_crash(0.8, song.rng), song.sample(3))
        tim = np.zeros(total)
        for k in range(10):
            add_at(tim, drum_tom(95, 0.3 + 0.05 * k, song.rng), song.sample(2 + k * 0.1))
        add_at(tim, drum_tom(90, 1.0, song.rng), song.sample(3))
        parts += [(cr, -27, 0.35, 0.2), (tim, -24, -0.1, 0.2)]
        ir = make_ir(2.2, 1.7, seed=82)
        target = -16.0
    elif kind == "failure":  # a slow, sorry descent ending low and minor (not a joke)
        song = _oneshot_song(72, 7, 903)
        total = song.N + ns(3.0)
        line = [(0, 1, 70, 0.6), (1, 1, 69, 0.55), (2, 1, 67, 0.55), (3, 1.5, 66, 0.55), (4.5, 2.5, 62, 0.5)]
        chords = [(0, 2, [58, 62, 65], 0.45), (2, 2.5, [55, 58, 61, 64], 0.45), (4.5, 2.5, [50, 55, 58, 62], 0.45)]
        bass = [(0, 2, 34, 0.6), (2, 2.5, 31, 0.6), (4.5, 2.5, 26, 0.7)]
        parts = [(_lin_notes(song, lambda f, d, v, r: inst_pad(f, d, v, r, cutoff=1400, attack=0.15, release=1.2),
                             line, total), -18, -0.1, 0.35),
                 (_lin_notes(song, inst_piano, chords, total, strum=0.04), -20, 0.15, 0.3),
                 (_lin_notes(song, inst_softbass, bass, total), -21, 0.0, 0.05)]
        thud = np.zeros(total)
        add_at(thud, drum_tom(70, 0.8, song.rng), song.sample(4.5))
        parts.append((thud, -26, 0.0, 0.2))
        ir = make_ir(3.0, 2.2, seed=83, bright_hz=4500)
        target = -19.0
    elif kind == "legendary":  # the motif in triumph: choir, brass, bells, a lift up a key
        song = _oneshot_song(120, 16, 904)
        total = song.N + ns(3.5)
        mel = [(0, 0.5, 65, 0.8), (0.5, 0.5, 67, 0.8), (1, 0.5, 70, 0.85), (1.5, 1.5, 74, 0.9),
               (3, 0.5, 72, 0.8), (3.5, 0.5, 70, 0.8), (4, 0.5, 67, 0.8), (4.5, 0.5, 69, 0.8), (5, 2, 72, 0.9),
               (7, 0.5, 67, 0.85), (7.5, 0.5, 69, 0.85), (8, 0.5, 72, 0.9), (8.5, 1.5, 76, 0.95), (10, 6, 79, 1.0)]
        ch = [(0, 3, [58, 62, 65, 69], 0.6), (3, 2, [55, 60, 63, 67], 0.6), (5, 2, [53, 57, 60, 65], 0.65),
              (7, 3, [60, 64, 67, 71], 0.7), (10, 6, [60, 64, 67, 72, 74], 0.8)]
        bass = [(0, 3, 34, 0.8), (3, 2, 39, 0.8), (5, 2, 41, 0.8), (7, 3, 36, 0.85), (10, 6, 36, 0.9)]
        parts = [(_lin_notes(song, inst_brass, mel, total), -16, 0.0, 0.3),
                 (_lin_notes(song, inst_choir, ch, total, strum=0.02), -20, -0.3, 0.45),
                 (_lin_notes(song, lambda f, d, v, r: inst_pad(f, d, v, r, cutoff=3000, attack=0.4), ch, total),
                  -22, 0.3, 0.4),
                 (_lin_notes(song, inst_softbass, bass, total), -20, 0.0, 0.0),
                 (_lin_notes(song, lambda f, d, v, r: glock(ns(d + 1.2), f, 0.5, v) * v,
                             [(10 + 0.1 * i, 1.0, m, 0.6) for i, m in enumerate((84, 88, 91, 96, 100))], total),
                  -26, 0.35, 0.4)]
        perc = np.zeros(total)
        for b in (0, 7, 10):
            add_at(perc, drum_crash(0.8, song.rng), song.sample(b))
        for k in range(12):
            add_at(perc, drum_tom(100, 0.3 + 0.05 * k, song.rng), song.sample(8.5 + k * 0.125))
        parts.append((perc, -25, 0.2, 0.2))
        ir = make_ir(3.2, 2.4, seed=84)
        target = -15.0
    else:
        raise ValueError(kind)
    dry = np.zeros((2, total))
    send = np.zeros(total)
    for trk, lvl, pan, snd in parts:
        x = trk * (dbg(lvl) / active_rms(trk))
        th = (np.clip(pan, -1, 1) + 1) * np.pi / 4
        dry[0] += x * np.cos(th)
        dry[1] += x * np.sin(th)
        send += x * snd
    s = hp(send, 180)
    wet = np.array([sps.fftconvolve(s, ir[0])[:total], sps.fftconvolve(s, ir[1])[:total]])
    out = dry + wet
    out = sps.sosfilt(sps.butter(2, 18.0 / (SR / 2.0), "highpass", output="sos"), out, axis=-1)
    a = np.max(np.abs(out), axis=0)
    idx = np.nonzero(a > a.max() * dbg(-62))[0]
    out = out[:, :idx[-1] + ns(0.05)] if len(idx) else out
    k = ns(0.25)
    out[:, -k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    k = ns(0.003)
    out[:, :k] *= np.sin(np.linspace(0, np.pi / 2, k)) ** 2
    return song, master(out, target=target, circular=False)


# =============================================================================
# Registry
# =============================================================================

# set name -> (function, tempo, key, character)
SETS = {
    "street": (street_set, 120, "Bb major", "warm, upbeat diner swing"),
    "train": (train_set, 112, "A minor", "rolling 16th shuffle, a train's momentum"),
    "space": (space_set, 96, "D lydian", "airy, synthetic, weightless"),
}

THEMES = {
    "title": (title_theme, True),
    "evening": (evening_theme, True),
    "results": (results_theme, True),
    "sting_closing": (lambda: sting("closing"), False),
    "sting_milestone": (lambda: sting("milestone"), False),
    "sting_failure": (lambda: sting("failure"), False),
    "sting_legendary": (lambda: sting("legendary"), False),
}


def music_files():
    """Every music file name (without extension)."""
    out = []
    for s in SETS:
        out += [f"{s}_base", f"{s}_groove", f"{s}_rush"]
    return out + list(THEMES)
