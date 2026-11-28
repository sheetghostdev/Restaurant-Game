"""Sound effect definitions for Mise en Chaos.

Every effect is a small function ``fn(rng) -> mono float array``.  The
``SFX`` table at the end names the files, their loudness category and how
many variants to render (``name_1`` .. ``name_N``; the game picks one at
random).  Nothing here uses a recording.
"""
from __future__ import annotations

import math

import numpy as np

from synth import *  # noqa: F401,F403  (DSP toolkit)


# =============================================================================
# Shared "body": short early reflections of a small tiled kitchen.  A dry
# synthetic hit sounds like it happens in a void; a handful of reflections
# 3-25 ms later, darker with each bounce, put it on a counter in a room.
# =============================================================================

def body(x, rng, size=1.0, mix=0.22, dark=4500.0):
    x = np.asarray(x, float)
    n = len(x) + ns(0.09 * size)
    out = pad(x, n)
    wet = np.zeros(n)
    for k in range(9):
        d = (0.003 + 0.0026 * k * size) * (1 + 0.15 * rng.standard_normal())
        g = (0.72 ** k) * rng.choice([-1.0, 1.0]) * rng.uniform(0.7, 1.0)
        at(wet, x * g, max(0.001, d))
    m = ns(0.07 * size)
    tail = lp(white(m, rng), 3000) * np.exp(-tvec(m) / (0.018 * size))
    diffuse = sps.fftconvolve(x, tail)[:n] / (np.sqrt(np.sum(tail ** 2)) + 1e-9)
    wet = lp(wet, dark) + 0.08 * pad(diffuse, n)
    return out + mix * wet


def vary(rng, amount=0.04):
    """A small random multiplier around 1 (pitch / timing variation)."""
    return float(1.0 + amount * rng.uniform(-1, 1))


# =============================================================================
# Sound effects.  Each generator takes a seeded RNG and returns a float array.
# =============================================================================

# ---- footsteps / handling ---------------------------------------------------

def footstep(rng, pitch=1.0):
    """Soft-soled shoe on kitchen tile: heel thud, a gritty scuff, then the
    toe a few tens of ms later.  Every variant moves the parts around."""
    pitch *= vary(rng, 0.05)
    n = ns(0.2)
    heel = 0.9 * thump(n, 88 * pitch, 1.7, tau=0.026 * vary(rng, 0.2), sweep_tau=0.009)
    heel += 0.6 * lp(white(n, rng), 1200 * pitch, 2) * env_perc(n, 0.0008, 0.011)
    heel += 0.32 * modal(n, [(235 * pitch, 1, 0.022), (405 * pitch, 0.6, 0.016), (700 * pitch, 0.3, 0.009)])
    scuff = bp(white(n, rng), 1500, 4800) * env_lin(n, [(0, 0), (0.006, 1), (0.03, 0.25), (0.06, 0)])
    x = heel + 0.12 * rng.uniform(0.5, 1.0) * norm(scuff)
    toe = 0.42 * lp(white(n, rng), 1100 * pitch, 2) * env_perc(n, 0.001, 0.009)
    toe += 0.22 * modal(n, [(300 * pitch * vary(rng, 0.05), 1, 0.013)])
    at(x, toe * rng.uniform(0.6, 1.0), 0.026 + 0.012 * rng.random())
    return body(lp(x, 2400 * pitch, 2), rng, size=1.2, mix=0.18, dark=2500)


def sfx_pickup(rng):
    """Hand closing on an item and lifting it: a quick cloth/skin rustle, a
    light knock as it leaves the counter, a soft upward 'lift' of air."""
    p = vary(rng, 0.08)
    n = ns(0.22)
    t = tvec(n)
    grab = sweep(white(n, rng), "bp", 1400 * p + 2600 * p * t / 0.22, q=1.1)
    grab = norm(grab) * env_lin(n, [(0, 0), (0.008, 1), (0.045, 0.35), (0.1, 0)])
    knock = wood(n, 520 * p, rng, decay=0.018, bright=0.8) + 0.35 * thump(n, 180 * p, 1.3, tau=0.015)
    x = 0.45 * grab
    at(x, 0.75 * knock, 0.012 + 0.008 * rng.random())
    f = 260 * p + 260 * p * (1 - np.exp(-t / 0.05))
    lift = np.sin(phase_of(f)) * env_lin(n, [(0, 0), (0.02, 0), (0.05, 1), (0.16, 0)])
    x += 0.12 * lift
    return body(lp(x, 7000), rng, size=0.8, mix=0.2)


def sfx_putdown(rng):
    """Item set down on a counter: contact thud, the item's own ring, and a
    tiny settle a few ms later (it rocks once)."""
    p = vary(rng, 0.1)
    n = ns(0.26)
    mat = rng.integers(3)  # wood, ceramic-ish, tin
    if mat == 0:
        ring = wood(n, 360 * p, rng, decay=0.045)
    elif mat == 1:
        ring = 0.6 * ceramic(n, 1250 * p, rng, decay=0.06) + 0.5 * wood(n, 420 * p, rng, decay=0.03)
    else:
        ring = 0.4 * metal(n, 880 * p, rng, decay=0.05) + 0.6 * wood(n, 380 * p, rng, decay=0.035)
    x = ring + 0.55 * thump(n, 118 * p, 1.4, tau=0.032)
    x += 0.25 * lp(white(n, rng), 2500) * env_perc(n, 0.0004, 0.004)
    settle = 0.25 * wood(ns(0.08), 470 * p, rng, decay=0.012) + 0.1 * thump(ns(0.08), 150 * p, 1.2, tau=0.01)
    at(x, settle * rng.uniform(0.5, 1.0), 0.028 + 0.025 * rng.random())
    return body(lp(x, 6000), rng, size=1.0, mix=0.24)


def sfx_drop_heavy(rng):
    n = ns(0.6)

    def impact(scale):
        y = thump(n, 52, 2.0, tau=0.13 * scale, sweep_tau=0.018)
        y += 0.7 * norm(bp(white(n, rng), 120, 1400)) * env_perc(n, 0.001, 0.045 * scale)
        y += 0.45 * wood(n, 165, rng, decay=0.09 * scale, bright=0.5)
        return y

    x = impact(1.0)
    at(x, 0.32 * impact(0.6), 0.10)
    at(x, 0.12 * impact(0.4), 0.165)
    return lp(x, 2800)


def sfx_crate_take(rng):
    n = ns(0.32)
    x = 0.8 * norm(grains(n, rng, 28, 0.17, 1200, 5000, amp_tau=0.1))
    at(x, 0.7 * wood(n, 610, rng, decay=0.022, bright=1.2), 0.035)
    at(x, 0.4 * thump(ns(0.1), 150, 1.3, tau=0.03), 0.06)
    return lp(x, 7000)


def chop(rng, pitch=1.0):
    """Knife through a crisp vegetable onto an end-grain board: a wet
    crunch, the board's thock, then the blade's tiny tick as it lifts."""
    pitch *= vary(rng, 0.06)
    n = ns(0.28)
    t = tvec(n)
    crunch = grains(n, rng, int(rng.integers(6, 12)), 0.016, 1800, 7000, gdur=(0.0015, 0.005))
    crunch = norm(crunch) * env_lin(n, [(0, 1), (0.016, 0.6), (0.02, 0)])
    juice = norm(bp(white(n, rng), 2500, 6500)) * env_perc(n, 0.002, 0.02)
    thock = wood(n, 360 * pitch, rng, decay=0.04 * vary(rng, 0.2), bright=1.3)
    thock += 0.65 * thump(n, 145 * pitch, 1.5, tau=0.03)
    x = 0.5 * crunch + 0.08 * rng.uniform(0.3, 1.0) * juice
    at(x, thock, 0.007 + 0.006 * rng.random())
    tick = metal(ns(0.06), 3900 * pitch * vary(rng, 0.05), rng, decay=0.008)
    at(x, 0.05 * tick, 0.09 + 0.03 * rng.random())
    return body(lp(x, 8000), rng, size=0.9, mix=0.25)


# ---- cooking ------------------------------------------------------------------

def sfx_sizzle_loop(rng):
    dur = 2.5
    N = ns(dur)
    hiss = cfilt(white(N, rng), lo=1800, hi=5000, order=3)
    hiss *= (0.75 + 0.25 * slow_noise(N, rng, 4)) * (0.8 + 0.2 * slow_noise(N, rng, 40, lo=12))
    crack = np.zeros(N)
    for _ in range(int(dur * 140)):
        add_at(crack, crackle(rng, 1500, 4500) * rng.exponential(0.3), rng.integers(N), wrap=True)
    fat = np.zeros(N)
    for _ in range(int(dur * 30)):
        add_at(fat, bubble(loguniform(rng, 900, 2500), rng.uniform(0.2, 1.0)), rng.integers(N), wrap=True)
    x = 0.3 * unit(hiss) + 0.5 * crack + 0.35 * fat
    return cfilt(x, hi=6500, order=3)


def sfx_fryer_loop(rng):
    dur = 2.5
    N = ns(dur)
    oil = unit(cfilt(white(N, rng), lo=400, hi=3500)) * (0.7 + 0.3 * slow_noise(N, rng, 8))
    hiss = unit(cfilt(white(N, rng), lo=3000, hi=7000))
    bub = np.zeros(N)
    for _ in range(int(dur * 90)):
        f0 = loguniform(rng, 220, 1400)
        add_at(bub, bubble(f0, rng.uniform(0.2, 1.0) * (300 / f0) ** 0.3), rng.integers(N), wrap=True)
    pops = np.zeros(N)
    for _ in range(int(dur * 12)):
        add_at(pops, crackle(rng, 1500, 5000) * rng.exponential(0.5), rng.integers(N), wrap=True)
    x = 0.1 * oil + 0.03 * hiss + 0.5 * bub + 0.2 * pops
    return cfilt(x, lo=80, hi=6000, order=3)


def sfx_ding(rng):
    n = ns(1.3)
    f = 1318.5  # E6
    x = small_bell(n, f, decay=0.9)
    x += 0.35 * fm_bell(n, f, ratio=3.5, index=1.2, idx_tau=0.08, tau=0.5)
    x += 0.15 * norm(bp(white(n, rng), 2500, 8000)) * env_perc(n, 0.0003, 0.0015)
    return lp(x, 9000)


def sfx_burn_warning(rng):
    n = ns(1.1)
    t = tvec(n)
    hiss = norm(bp(white(n, rng), 250, 2200)) * env_lin(n, [(0, 0), (0.15, 1), (0.8, 0.9), (1.1, 0)])
    hiss *= 0.75 + 0.25 * np.sin(TAU * 5 * t)
    crack = np.zeros(n)
    for _ in range(70):
        ti = 1.0 * math.sqrt(rng.random())  # denser towards the end
        at(crack, crackle(rng, 1200, 4500) * rng.exponential(0.5) * (0.4 + 0.6 * ti), ti)
    for _ in range(8):
        at(crack, crackle(rng, 500, 1200, tau=(0.003, 0.008)) * rng.uniform(0.5, 1.0), rng.uniform(0.1, 1.0))
    tone = np.zeros(n)  # soft worried "uh-oh" (G4 -> E4, sagging)
    for t0, fa, fb, d in [(0.05, 392.0, 380.0, 0.22), (0.31, 330.0, 300.0, 0.42)]:
        m = ns(d)
        tt = tvec(m)
        fr = (fa + (fb - fa) * tt / d) * (1 + 0.012 * np.sin(TAU * 6 * tt))
        ph = phase_of(fr)
        s = np.sin(ph) + 0.3 * np.sin(2 * ph) + 0.12 * np.sin(3 * ph)
        s *= env_lin(m, [(0, 0), (0.02, 1), (d - 0.06, 0.8), (d, 0)])
        at(tone, s, t0)
    x = 0.3 * hiss + 0.5 * norm(crack) + 0.4 * norm(lp(tone, 1800))
    return lp(x, 7000)


def sfx_coffee_brew_loop(rng):
    dur = 2.4
    N = ns(dur)
    t = tvec(N)
    ph = TAU * 50.0 * t  # 50 Hz vibratory pump: exactly 120 cycles per loop
    buzz = sum(a * np.sin(k * ph + rng.uniform(0, TAU))
               for k, a in [(1, 0.35), (2, 0.7), (3, 0.6), (4, 0.4), (5, 0.25), (6, 0.15), (8, 0.08)])
    buzz = cfilt(buzz, hi=700) * (0.85 + 0.15 * slow_noise(N, rng, 3))
    gurgle = np.zeros(N)
    centers = [0.3, 1.1, 1.8]
    for _ in range(70):
        c = centers[rng.integers(len(centers))] + rng.normal(0, 0.18)
        f0 = loguniform(rng, 120, 480)
        add_at(gurgle, bubble(f0, rng.uniform(0.3, 1.0), xi=0.15), c * SR, wrap=True)
    stream = unit(cfilt(white(N, rng), lo=500, hi=2600)) * (0.6 + 0.4 * slow_noise(N, rng, 25, lo=6))
    steam = unit(cfilt(white(N, rng), lo=3500, hi=7000))
    x = 0.25 * unit(buzz) + 0.9 * gurgle + 0.15 * stream + 0.025 * steam
    return cfilt(x, lo=70, hi=5000, order=3)


def sfx_coffee_done(rng):
    n = ns(0.85)
    x = np.zeros(n)
    for t0, f, d in [(0.0, 783.99, 0.22), (0.17, 1046.5, 0.45)]:  # G5 -> C6
        m = ns(d + 0.3)
        tt = tvec(m)
        s = (np.sin(TAU * f * tt) + 0.18 * np.sin(TAU * 2 * f * tt) + 0.06 * np.sin(TAU * 3 * f * tt))
        s *= env_perc(m, 0.006, d * 0.6)
        s += 0.12 * np.sin(TAU * 2.76 * f * tt) * env_perc(m, 0.001, 0.05)
        at(x, s, t0)
    return x


def sfx_fridge_open(rng):
    n = ns(1.1)
    t = tvec(n)
    x = 0.4 * norm(bp(white(n, rng), 250, 1100)) * env_lin(n, [(0, 0), (0.04, 0.5), (0.07, 0)])
    m = ns(0.3)
    pop = thump(m, 70, 2.2, tau=0.05, sweep_tau=0.012)
    pop += 0.6 * norm(lp(white(m, rng), 600)) * env_perc(m, 0.001, 0.03)
    at(x, pop, 0.06)
    hum_env = env_lin(n, [(0, 0), (0.15, 0), (0.55, 1), (1.1, 1)])
    ph = TAU * 60.0 * t
    hum = np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.25 * np.sin(3 * ph)
    fan = unit(lp(hp(white(n, rng), 120), 900))
    air = norm(bp(white(n, rng), 600, 3500)) * env_lin(n, [(0, 0), (0.08, 0), (0.18, 1), (0.6, 0.3), (1.1, 0.2)])
    x += hum_env * (0.12 * hum + 0.05 * fan) + 0.12 * air
    return x


def sfx_fridge_close(rng):
    n = ns(0.45)
    x = thump(n, 72, 1.8, tau=0.07, sweep_tau=0.015)
    x += 0.6 * norm(lp(white(n, rng), 380)) * env_perc(n, 0.002, 0.04)
    at(x, 0.3 * norm(bp(white(n, rng), 250, 900)) * env_perc(n, 0.004, 0.025), 0.004)
    at(x, 0.12 * modal(ns(0.05), [(1900, 1, 0.006), (3100, 0.5, 0.004)]), 0.018)
    return lp(x, 3500)


# ---- bells, dishes ------------------------------------------------------------

def sfx_door_bell(rng):
    n = ns(1.2)
    x = np.zeros(n)
    hits = [(0.0, 1396.9, 1.0), (0.012, 1760.0, 0.45), (0.11, 2093.0, 0.75),
            (0.125, 1396.9, 0.3), (0.23, 1760.0, 0.55), (0.36, 2093.0, 0.22)]
    for t0, f, a in hits:
        m = n - ns(t0)
        b = small_bell(m, f * (1 + 0.002 * rng.standard_normal()), decay=0.45)
        b += 0.1 * norm(bp(white(m, rng), 3000, 7000)) * env_perc(m, 0.0003, 0.002)
        at(x, a * b, t0)
    return lp(x, 9500)


def sfx_dish_clink(rng):
    p = vary(rng, 0.07)
    n = ns(0.5)
    x = ceramic(n, 2050 * p, rng, decay=0.22 * vary(rng, 0.2))
    at(x, 0.3 * ceramic(n, 2350 * p * vary(rng, 0.04), rng, decay=0.12), 0.025 + 0.02 * rng.random())
    x += 0.4 * thump(n, 160 * p, 1.3, tau=0.012)
    return lp(x, 9000)


def sfx_dish_stack(rng):
    n = ns(0.75)
    x = np.zeros(n)
    for t0, f, a in [(0.0, 1650, 1.0), (0.045, 2100, 0.6), (0.1, 1850, 0.8), (0.17, 2400, 0.5), (0.26, 1950, 0.4)]:
        m = n - ns(t0)
        f *= 1 + 0.02 * rng.standard_normal()
        c = ceramic(m, f, rng, decay=0.15) + 0.6 * modal(m, [(f * 0.23, 1, 0.02), (f * 0.41, 0.6, 0.015)])
        at(x, a * c, t0)
    x += 0.15 * norm(grains(n, rng, 20, 0.3, 2000, 6000, gdur=(0.002, 0.005), amp_tau=0.15))
    return lp(x, 8500)


# ---- washing ------------------------------------------------------------------

def sfx_wash_loop(rng):
    dur = 2.4
    N = ns(dur)
    water = unit(cfilt(white(N, rng), lo=350, hi=4200))
    water *= 0.6 + 0.4 * np.abs(slow_noise(N, rng, 35, lo=5))
    drops = np.zeros(N)
    for _ in range(int(dur * 120)):
        add_at(drops, bubble(loguniform(rng, 700, 3500), rng.uniform(0.1, 0.6)), rng.integers(N), wrap=True)
    scrub = np.zeros(N)
    for i in range(4):  # 4 brush strokes per loop
        m = ns(0.55)
        tt = tvec(m)
        bristle = 0.65 + 0.35 * norm(lp(white(m, rng), 120))
        s = bp(white(m, rng), 900 if i % 2 else 1300, 4200) * np.sin(np.pi * tt / 0.55) ** 2 * bristle
        add_at(scrub, s, (i * 0.6 + 0.02) * SR, wrap=True)
    sink = unit(cfilt(white(N, rng), lo=120, hi=500))
    x = 0.45 * water + 0.5 * drops + 0.45 * unit(scrub) + 0.15 * sink
    return cfilt(x, hi=5000, order=3)


def sfx_dishwasher_loop(rng):
    dur = 3.0
    N = ns(dur)
    t = tvec(N)
    ph = TAU * 100.0 * t  # whole periods
    hum = np.sin(ph) + 0.4 * np.sin(2 * ph) + 0.2 * np.sin(3 * ph) + 0.1 * np.sin(4 * ph)
    swish = unit(cfilt(white(N, rng), lo=250, hi=1600))
    swish *= (0.35 + 0.65 * (0.5 + 0.5 * np.sin(TAU * 1.0 * t)) ** 2) * (0.8 + 0.2 * slow_noise(N, rng, 12, lo=3))
    spatter = np.zeros(N)
    for _ in range(int(dur * 60)):
        add_at(spatter, bubble(loguniform(rng, 400, 1800), rng.uniform(0.2, 1.0)), rng.integers(N), wrap=True)
    x = 0.12 * hum + 0.6 * swish + 0.3 * spatter
    return cfilt(x, lo=40, hi=1800)


def sfx_dishwasher_done(rng):
    n = ns(0.95)
    x = np.zeros(n)
    f = 1760.0
    for i in range(3):
        m = ns(0.14)
        tt = tvec(m)
        s = np.sin(TAU * f * tt) + 0.2 * np.sin(TAU * 3 * f * tt)
        s *= env_lin(m, [(0, 0), (0.006, 1), (0.13, 0.9), (0.14, 0)])
        at(x, s, 0.02 + i * 0.28)
    return lp(x, 7000)


# ---- money --------------------------------------------------------------------

def sfx_cash_register(rng):
    n = ns(1.2)
    x = np.zeros(n)
    m = ns(0.12)
    clack = modal(m, [(1250, 1, 0.02), (2650, 0.6, 0.012), (3900, 0.35, 0.008)])
    clack += 0.6 * norm(bp(white(m, rng), 700, 4500)) * env_perc(m, 0.0005, 0.006)
    clack += 0.5 * thump(m, 170, 1.4, tau=0.025)
    at(x, clack, 0.0)
    m = ns(0.13)
    tt = tvec(m)
    slide = norm(bp(white(m, rng), 400, 2500)) * env_lin(m, [(0, 0), (0.02, 1), (0.12, 0.6), (0.13, 0)])
    slide *= 0.7 + 0.3 * np.sin(TAU * 70 * tt)
    at(x, 0.3 * slide, 0.03)
    at(x, 0.5 * thump(ns(0.1), 140, 1.3, tau=0.02) + 0.3 * wood(ns(0.1), 700, rng, decay=0.015), 0.15)
    for t0, f, a in [(0.12, 2217.5, 1.0), (0.128, 3322.4, 0.5)]:
        at(x, a * small_bell(n - ns(t0), f, decay=0.55), t0)
    return lp(x, 10000)


def sfx_coin(rng):
    """Two coins meeting, then one settling: inharmonic disc modes with
    a small random spread, and a soft two-note sparkle on top."""
    p = vary(rng, 0.05)
    n = ns(0.6)
    disc = lambda f: [(f, 1, 0.16), (f * 1.47, 0.6, 0.11), (f * 2.09, 0.3, 0.07), (f * 2.68, 0.12, 0.04)]
    x = modal(n, disc(2950 * p)) + 0.2 * click(n, rng, 8000, 0.0008)
    gap = 0.06 + 0.035 * rng.random()
    at(x, 0.45 * modal(n, disc(3070 * p * vary(rng, 0.03))), gap)
    at(x, 0.18 * modal(ns(0.2), disc(3300 * p * vary(rng, 0.03))), gap + 0.05 + 0.03 * rng.random())
    notes = [(1975.5, 2637.0), (2093.0, 2793.8), (1760.0, 2637.0), (2217.5, 2960.0)][rng.integers(4)]
    for t0, f in zip((0.03, 0.085), notes):
        m = ns(0.25)
        at(x, 0.3 * np.sin(TAU * f * tvec(m)) * env_perc(m, 0.002, 0.07), t0)
    return body(lp(x, 10000), rng, size=0.7, mix=0.15, dark=7000)


def sfx_money_spend(rng):
    n = ns(0.5)
    x = 0.6 * norm(bp(white(n, rng), 1500, 6000)) * env_perc(n, 0.001, 0.012)
    x += 0.35 * norm(bp(white(n, rng), 900, 4500)) * env_lin(n, [(0, 0), (0.01, 0), (0.04, 1), (0.09, 0)])
    at(x, 0.45 * modal(n, [(2700, 1, 0.12), (3970, 0.5, 0.08), (5600, 0.2, 0.04)]), 0.07)
    at(x, 0.3 * modal(n, [(2350, 1, 0.1), (3450, 0.5, 0.06)]), 0.13)
    return lp(x, 9000)


# ---- customers ----------------------------------------------------------------

def _utterance(rng, f0_base, dur):
    """A few unintelligible 'syllables' of formant-synthesized babble."""
    n = ns(dur)
    t = tvec(n)
    nsyl = max(1, int(round(dur * rng.uniform(4.0, 6.0))))
    edges = np.linspace(0, dur, nsyl + 1)
    edges[1:-1] += rng.uniform(-0.25, 0.25, nsyl - 1) * (dur / nsyl)
    centers = 0.5 * (edges[:-1] + edges[1:])
    keys = list(VOWELS)
    vow = [VOWELS[keys[rng.integers(len(keys))]] for _ in range(nsyl)]
    F = [np.interp(t, centers, [v[i] * rng.uniform(0.92, 1.08) for v in vow]) for i in range(3)]
    amp = np.zeros(n)
    for i in range(nsyl):
        s, e = edges[i], edges[i + 1]
        seg = (t >= s) & (t < e)
        amp[seg] = rng.uniform(0.55, 1.0) * np.sin(np.pi * (t[seg] - s) / (e - s)) ** 0.7
    accent = np.interp(t, centers, rng.uniform(-0.06, 0.08, nsyl))
    f0 = f0_base * (1.1 - 0.18 * t / dur) * (1 + accent) * (1 + 0.01 * np.sin(TAU * 5.5 * t))
    x = voice(f0, F, amp, tilt=1.0, maxf=3800)
    for s in edges[:-1]:  # occasional consonant hiss
        if rng.random() < 0.4:
            m = ns(0.03)
            at(x, 0.05 * norm(bp(white(m, rng), 2000, 5000)) * np.hanning(m), s)
    return x * smoothstep(t / 0.02) * smoothstep((dur - t) / 0.03)


def sfx_crowd_loop(rng):
    dur = 4.0
    N = ns(dur)
    x = np.zeros(N)
    for v in range(14):
        f0 = rng.uniform(95, 140) if v % 2 == 0 else rng.uniform(170, 240)
        level = rng.uniform(0.3, 1.0)
        pos = rng.uniform(0, dur)
        covered = 0.0
        while covered < dur * 0.7:
            d = rng.uniform(0.5, 1.6)
            u = _utterance(rng, f0 * rng.uniform(0.95, 1.05), d)
            add_at(x, level * u, pos * SR, wrap=True)
            gap = rng.uniform(0.15, 0.8)
            pos += d + gap
            covered += d + gap
    x = cfilt(x, lo=180, hi=2600, order=2)
    room = make_ir(0.7, 0.55, seed=5, predelay=0.008, bright_hz=3000, dark_hz=1200)[0]
    x = unit(x) + 0.5 * unit(cconv(x, room))
    clinks = np.zeros(N)
    for _ in range(7):
        m = ns(0.3)
        c = ceramic(m, rng.uniform(1700, 2600), rng, decay=rng.uniform(0.08, 0.18))
        add_at(clinks, c * rng.uniform(0.3, 1.0), rng.integers(N), wrap=True)
    clinks = cfilt(clinks, hi=3500, order=3)
    tone = colored(N, rng, -4.5)
    tone = cfilt(tone, lo=60, hi=800)
    return x + 0.1 * norm(clinks) * np.max(np.abs(x)) + 0.08 * unit(tone)


def sfx_customer_happy(rng):
    n = ns(0.45)
    x = np.zeros(n)
    for t0, d, fa, fb, a in [(0.0, 0.13, 390, 430, 0.75), (0.16, 0.24, 440, 660, 1.0)]:  # "mm-HM!"
        m = ns(d)
        tt = tvec(m)
        u = tt / d
        f0 = (fa + (fb - fa) * (1 - (1 - u) ** 2)) * (1 + 0.012 * np.sin(TAU * 7 * tt))
        op = smoothstep((u - 0.2) / 0.6)  # nasal hum opening up slightly
        F = (280 + 180 * op, 1100 + 500 * op, 2500 + 0 * op)
        amp = env_lin(m, [(0, 0), (0.025, 1), (d - 0.04, 0.85), (d, 0)])
        at(x, a * norm(voice(f0, F, amp, gains=(1.0, 0.35, 0.15), tilt=1.2, maxf=5000)), t0)
    return lp(x, 5000)


def sfx_customer_angry(rng):
    n = ns(0.62)
    d = 0.55
    m = ns(d)
    tt = tvec(m)
    u = tt / d
    f0 = 165 * (1 - 0.42 * u ** 0.8) * (1 + 0.03 * np.sin(TAU * 28 * tt))
    F = (520 - 80 * u, 950 - 100 * u, 2300 + 0 * u)
    amp = env_lin(m, [(0, 0), (0.04, 1), (0.4, 0.85), (d, 0)]) * (0.75 + 0.25 * np.sin(TAU * 30 * tt))
    x = norm(voice(f0, F, amp, tilt=1.1, maxf=3500))
    x += 0.08 * norm(bp(white(m, rng), 400, 1800)) * env_lin(m, [(0, 0), (0.02, 1), (0.08, 0)])
    return lp(pad(x, n), 2600)


def sfx_order_ready(rng):
    n = ns(0.42)
    x = np.zeros(n)
    for t0, f, d, a in [(0.0, 1046.5, 0.09, 0.85), (0.085, 1568.0, 0.22, 1.0)]:  # C6 -> G6
        m = ns(d + 0.15)
        tt = tvec(m)
        ph = phase_of(f * (1 - 0.03 * np.exp(-tt / 0.012)))
        s = (np.sin(ph) + 0.25 * np.sin(2 * ph) + 0.08 * np.sin(3 * ph)) * env_perc(m, 0.003, d * 0.55)
        at(x, a * s, t0)
    return lp(x, 9000)


def sfx_serve(rng):
    n = ns(0.9)
    x = 0.9 * thump(n, 130, 1.5, tau=0.035) + 0.5 * ceramic(n, 950, rng, decay=0.06)
    x += 0.25 * ceramic(n, 2300, rng, decay=0.1)
    for i, f in enumerate((1396.9, 1760.0, 2093.0, 2793.8)):  # F6 A6 C7 F7 sparkle
        t0 = 0.07 + 0.045 * i
        at(x, (0.24 - 0.03 * i) * glock(n - ns(t0), f, decay=0.25), t0)
    x += 0.015 * norm(bp(white(n, rng), 4000, 7000)) * env_lin(n, [(0, 0), (0.08, 0), (0.2, 1), (0.6, 0)])
    return lp(x, 10000)


# ---- delivery truck -----------------------------------------------------------

def sfx_truck_engine_loop(rng):
    dur = 2.0
    N = ns(dur)
    x = np.zeros(N)
    pulses = 48  # 24 Hz firing rate, whole pulses per loop
    cyl = (1.0, 0.82, 0.93, 0.78)
    for k in range(pulses):
        m = ns(0.09)
        tt = tvec(m)
        p = np.sin(TAU * 62 * tt) * np.exp(-tt / 0.028) + 0.7 * np.sin(TAU * 124 * tt + 0.5) * np.exp(-tt / 0.016)
        p += 0.45 * np.sin(TAU * 187 * tt + 0.9) * np.exp(-tt / 0.012)
        p *= smoothstep(tt / 0.002)
        p += 0.35 * norm(bp(white(m, rng), 120, 700)) * np.exp(-tt / 0.02)
        p += 0.35 * np.sin(TAU * 248 * tt + 1.3) * np.exp(-tt / 0.01)  # valve-train 'tick' body
        p += 0.06 * norm(bp(white(m, rng), 900, 2400)) * np.exp(-tt / 0.004)
        add_at(x, cyl[k % 4] * rng.uniform(0.9, 1.1) * p, (k + 0.5) * N / pulses + rng.normal(0, 8), wrap=True)
    rumble = cfilt(colored(N, rng, -6), lo=25, hi=180)
    x = unit(x) + 0.35 * unit(rumble)
    x = cfilt(x, lo=25, hi=1600)
    return np.tanh(1.5 * x / np.max(np.abs(x)))


def sfx_truck_beep(rng):
    m = ns(0.34)
    tt = tvec(m)
    f = 1100.0
    s = np.sin(TAU * f * tt) + 0.22 * np.sin(TAU * 3 * f * tt) + 0.08 * np.sin(TAU * 5 * f * tt)
    s *= env_lin(m, [(0, 0), (0.008, 1), (0.32, 1), (0.34, 0)])
    return lp(pad(s, ns(0.4)), 7000)


def _horn_tone(f, n):
    t = tvec(n)
    fr = f * (1 + 0.04 * np.exp(-t / 0.03)) * (1 + 0.003 * np.sin(TAU * 5.5 * t))
    ph = phase_of(fr)
    out = np.zeros(n)
    for k in range(1, int(5000 / f) + 1):
        fk = k * f
        g = 1 / (1 + ((fk - 480) / 350) ** 2) + 0.5 / (1 + ((fk - 1350) / 500) ** 2) + 0.04
        out += g / k ** 0.9 * np.sin(k * ph)
    return out


def sfx_truck_horn(rng):
    n = ns(1.05)
    x = np.zeros(n)
    for t0, d in [(0.0, 0.17), (0.27, 0.62)]:  # "honk-hooonk", Bb3 + D4 (major third)
        m = ns(d)
        tone = _horn_tone(233.1, m) + 0.9 * _horn_tone(293.7, m)
        tone *= env_lin(m, [(0, 0), (0.025, 1), (d - 0.05, 0.95), (d, 0)])
        at(x, tone, t0)
    x = np.tanh(1.2 * x / np.max(np.abs(x)))
    return lp(x, 3200)


# ---- hazards --------------------------------------------------------------------

def sfx_alarm_loop(rng):
    N = ns(1.5)
    n_idx = np.arange(N)
    seg = N / 4.0
    hi_f, lo_f = 932.3, 698.5  # Bb5 / F5 alternating
    k = (n_idx // seg).astype(int)
    pos = n_idx - k * seg
    cur = np.where(k % 2 == 0, hi_f, lo_f)
    prev = np.where(k % 2 == 0, lo_f, hi_f)
    f = prev + (cur - prev) * smoothstep(pos / ns(0.012))
    f *= np.round(f.sum() / SR) / (f.sum() / SR)  # whole cycles per loop
    ph = TAU * np.cumsum(f) / SR
    tone = (np.sin(ph) + 0.15 * np.sin(2 * ph) + 0.3 * np.sin(3 * ph) + 0.12 * np.sin(5 * ph)
            + 0.05 * np.sin(7 * ph))
    amp = 0.82 + 0.18 * np.exp(-pos / ns(0.06)) * smoothstep(pos / ns(0.004))
    return cfilt(tone * amp, hi=5000)


def sfx_fire_loop(rng):
    dur = 3.0
    N = ns(dur)
    roar = cfilt(colored(N, rng, -6), lo=70, hi=450) * (0.75 + 0.25 * slow_noise(N, rng, 2))
    flame = cfilt(white(N, rng), lo=700, hi=3200) * (0.5 + 0.5 * np.abs(slow_noise(N, rng, 10, lo=2)))
    crack = np.zeros(N)
    for _ in range(int(dur * 22)):
        p0 = rng.integers(N)
        amp = rng.exponential(0.4)
        for j in range(rng.choice([1, 1, 1, 2, 3])):
            c = crackle(rng, 1000, 4500, tau=(0.001, 0.004)) * amp * rng.uniform(0.4, 1.0)
            add_at(crack, c, p0 + j * ns(rng.uniform(0.003, 0.02)), wrap=True)
    pops = np.zeros(N)
    for _ in range(int(dur * 3)):
        add_at(pops, crackle(rng, 350, 1200, tau=(0.004, 0.012)) * rng.uniform(0.6, 1.2), rng.integers(N), wrap=True)
    x = 0.3 * unit(roar) + 0.1 * unit(flame) + 0.6 * crack + 0.5 * pops
    return cfilt(x, hi=6000, order=3)


def sfx_extinguisher_loop(rng):
    N = ns(2.0)
    spray = unit(cfilt(white(N, rng), lo=450, hi=4200, order=3)) * (0.85 + 0.15 * slow_noise(N, rng, 22, lo=6))
    rumble = unit(cfilt(white(N, rng), lo=60, hi=350))
    whistle = unit(cfilt(white(N, rng), lo=2900, hi=3300, order=4))
    return spray + 0.35 * rumble + 0.08 * whistle


def sfx_breakdown(rng):
    n = ns(1.35)
    x = modal(n, [(105, 1, 0.16), (250, 0.75, 0.11), (455, 0.5, 0.08), (820, 0.3, 0.05), (1380, 0.18, 0.03)])
    x += 0.6 * norm(lp(white(n, rng), 700)) * env_perc(n, 0.001, 0.03) + 0.7 * thump(n, 55, 1.8, tau=0.12)
    m = ns(0.42)
    gate = np.zeros(m)
    for _ in range(30):
        g0 = rng.integers(m)
        gl = ns(rng.uniform(0.003, 0.015))
        gate[g0:g0 + gl] = np.maximum(gate[g0:g0 + gl], np.hanning(gl)[:len(gate[g0:g0 + gl])] * rng.uniform(0.4, 1))
    buzz = bp(additive(120.0, [1 / k for k in range(1, 40)], m, maxf=4000), 400, 3000)
    fizz = (norm(bp(white(m, rng), 2500, 7000)) + 0.4 * norm(buzz)) * gate * env_lin(m, [(0, 1), (0.42, 0.2)])
    at(x, 0.4 * fizz, 0.04)
    m = ns(1.25)
    tt = tvec(m)
    whirr = additive(45 + 260 * np.exp(-tt / 0.38), [1 / k ** 1.3 for k in range(1, 13)], maxf=2500)
    whirr = lp(whirr * env_lin(m, [(0, 0), (0.03, 1), (1.25, 0)]) ** 1.5, 1400)
    at(x, 0.45 * norm(whirr), 0.08)
    at(x, 0.15 * metal(ns(0.3), 900, rng, decay=0.08), 0.98)
    return lp(x, 8000)


def _ratchet(rng, dur, rate):
    m = ns(dur + 0.03)
    out = np.zeros(m)
    for i in range(int(dur * rate)):
        u = rng.uniform(0.97, 1.03)
        c = modal(ns(0.03), [(3100 * u, 1, 0.006), (4650 * u, 0.6, 0.004), (2200 * u, 0.5, 0.008)])
        c += 0.5 * click(ns(0.03), rng, 6000, 0.001)
        at(out, c * rng.uniform(0.7, 1.0), i / rate)
    return out * env_lin(m, [(0, 0.6), (dur * 0.5, 1.0), (dur + 0.03, 0.7)])


def sfx_repair_loop(rng):
    N = ns(2.0)
    x = np.zeros(N)
    add_at(x, _ratchet(rng, 0.36, 20), 0.05 * SR, wrap=True)
    add_at(x, _ratchet(rng, 0.36, 21), 0.62 * SR, wrap=True)
    clank = metal(ns(0.5), 640, rng, decay=0.22) + 0.4 * thump(ns(0.5), 160, 1.4, tau=0.03)
    add_at(x, 0.9 * clank, 1.25 * SR, wrap=True)
    add_at(x, 0.35 * metal(ns(0.3), 820, rng, decay=0.1), 1.62 * SR, wrap=True)
    return cfilt(x, hi=9000)


def sfx_repair_done(rng):
    n = ns(1.1)
    x = modal(n, [(180, 1, 0.08), (420, 0.6, 0.05), (760, 0.35, 0.03)]) + thump(n, 90, 1.5, tau=0.06)
    x += 0.4 * norm(lp(white(n, rng), 1200)) * env_perc(n, 0.001, 0.01)
    at(x, 0.45 * modal(n, [(2600, 1, 0.12), (3900, 0.5, 0.08), (6100, 0.2, 0.04)]), 0.11)
    at(x, 0.5 * glock(n - ns(0.23), 1046.5, decay=0.45), 0.23)
    at(x, 0.55 * glock(n - ns(0.31), 1568.0, decay=0.5), 0.31)
    return lp(x, 10000)


def sfx_mop_loop(rng):
    dur = 2.4
    N = ns(dur)
    x = np.zeros(N)
    for i in range(3):
        m = ns(0.7)
        tt = tvec(m)
        center = 500 + 900 * tt / 0.7 if i % 2 == 0 else 1400 - 900 * tt / 0.7
        s = sweep(white(m, rng), "bp", center, q=0.9)
        slosh = 0.6 + 0.4 * norm(np.abs(lp(white(m, rng), 30)))
        s *= np.sin(np.pi * tt / 0.7) ** 1.5 * slosh
        add_at(x, norm(s), (i * 0.8 + 0.05) * SR, wrap=True)
    m = ns(0.11)
    tt = tvec(m)
    ph = phase_of(1500 * (1 + 0.05 * np.sin(TAU * 28 * tt)) * (1 + 0.15 * tt / 0.11))
    sq = (np.sin(ph) + 0.3 * np.sin(2 * ph) + 0.1 * np.sin(3 * ph)) * env_lin(m, [(0, 0), (0.015, 1), (0.09, 0.7), (0.11, 0)])
    add_at(x, 0.22 * sq, 1.52 * SR, wrap=True)
    for _ in range(6):
        add_at(x, bubble(loguniform(rng, 500, 1500), 0.2), rng.integers(N), wrap=True)
    x += 0.04 * unit(cfilt(white(N, rng), lo=300, hi=2500)) * (0.7 + 0.3 * slow_noise(N, rng, 3))
    return cfilt(x, lo=150, hi=5000, order=3)


def sfx_splash(rng):
    n = ns(0.9)
    x = 0.7 * norm(lp(white(n, rng), 2200)) * env_perc(n, 0.001, 0.025) + 0.5 * thump(n, 85, 1.6, tau=0.04)
    x += 0.5 * norm(bp(white(n, rng), 350, 3800)) * env_perc(n, 0.004, 0.14)
    for _ in range(45):
        ti = 0.02 + rng.exponential(0.13)
        if ti < 0.8:
            at(x, bubble(loguniform(rng, 500, 2800), rng.uniform(0.2, 0.8) * np.exp(-ti / 0.3)), ti)
    return lp(x, 8000)


def sfx_glass_break(rng):
    n = ns(0.95)
    x = 0.7 * norm(bp(white(n, rng), 1200, 6000)) * env_perc(n, 0.0005, 0.01) + 0.4 * thump(n, 160, 1.4, tau=0.02)
    for _ in range(50):
        ti = rng.exponential(0.11)
        if ti > 0.75:
            continue
        f = loguniform(rng, 2200, 6800)
        s = modal(ns(0.2), [(f, 1, rng.uniform(0.03, 0.11)), (f * rng.uniform(1.3, 1.7), 0.5, 0.03)])
        at(x, s * rng.uniform(0.15, 0.55) * np.exp(-ti / 0.25), ti)
    x += 0.12 * norm(bp(white(n, rng), 1800, 5500)) * env_perc(n, 0.002, 0.12)
    return lp(x, 8500)


# ---- UI / stings ---------------------------------------------------------------

def sfx_ui_click(rng):
    n = ns(0.07)
    t = tvec(n)
    x = np.sin(TAU * 1400 * t) * env_perc(n, 0.0005, 0.009)
    x += 0.35 * np.sin(TAU * 420 * t) * env_perc(n, 0.0005, 0.012) + 0.15 * click(n, rng, 5000, 0.0008)
    return x


def sfx_ui_hover(rng):
    n = ns(0.05)
    t = tvec(n)
    return np.sin(TAU * 2000 * t) * env_perc(n, 0.002, 0.009) + 0.3 * np.sin(TAU * 4000 * t) * env_perc(n, 0.002, 0.004)


def _blips(notes, n, harm=(1.0, 0.2, 0.0)):
    x = np.zeros(n)
    for t0, f, tau, a in notes:
        m = ns(tau * 6)
        tt = tvec(m)
        s = sum(h * np.sin(TAU * f * (k + 1) * tt) for k, h in enumerate(harm) if h)
        at(x, a * s * env_perc(m, 0.002, tau), t0)
    return x


def sfx_ui_confirm(rng):
    return _blips([(0.0, 1318.5, 0.05, 0.8), (0.065, 1760.0, 0.12, 1.0)], ns(0.35))  # E6 -> A6


def sfx_ui_back(rng):
    return lp(_blips([(0.0, 784.0, 0.04, 0.9), (0.06, 587.3, 0.08, 1.0)], ns(0.3), harm=(1.0, 0.0, 0.11)), 5000)


def sfx_ping(rng):
    n = ns(0.75)
    t = tvec(n)
    ph = phase_of(1760 * (1 - 0.04 * np.exp(-t / 0.01)))
    s = (np.sin(ph) + 0.3 * np.sin(2 * ph) * np.exp(-t / 0.08) + 0.1 * np.sin(3 * ph) * np.exp(-t / 0.04))
    s *= env_perc(n, 0.002, 0.18)
    x = s.copy()
    at(x, 0.3 * lp(s, 3000), 0.13)
    at(x, 0.12 * lp(s, 2000), 0.26)
    return x


def sfx_open_sign(rng):
    n = ns(1.4)
    x = 0.55 * small_bell(n, 1760.0, decay=0.6)
    at(x, 0.3 * small_bell(n, 2217.5, decay=0.5), 0.02)
    for i, m in enumerate((77, 81, 84, 89)):  # F5 A5 C6 F6 rising
        t0 = 0.06 + 0.085 * i
        at(x, (0.45 + 0.1 * i) * glock(n - ns(t0), mtof(m), decay=0.5), t0)
    for m in (65, 69, 72, 76, 79):  # Fmaj9 bloom
        at(x, 0.22 * inst_epiano(mtof(m), 0.75, 0.6, rng), 0.42 + 0.006 * rng.random())
    for t0, m in ((0.45, 96), (0.52, 101)):
        at(x, 0.15 * glock(n - ns(t0), mtof(m), decay=0.3), t0)
    return lp(x, 10000)


def sfx_day_end(rng):
    n = ns(1.7)
    x = np.zeros(n)
    for i, m in enumerate((84, 81, 77, 72)):  # C6 A5 F5 C5 descending
        at(x, inst_vibes(mtof(m), 0.6, 0.7, rng), 0.17 * i)
    for m in (65, 69, 72, 76):  # Fmaj7 to settle
        at(x, 0.6 * inst_vibes(mtof(m), 0.9, 0.5, rng), 0.7)
    t = tvec(n)
    x *= 1.0 - 0.22 * (0.5 + 0.5 * np.sin(TAU * 5.0 * t))
    return lp(x, 6000)


def sfx_level_up(rng):
    n = ns(1.15)
    x = np.zeros(n)
    for t0, m, d in [(0.0, 72, 0.09), (0.09, 77, 0.09), (0.18, 81, 0.09), (0.27, 84, 0.6)]:
        at(x, inst_brass(mtof(m), d, 0.9, rng), t0)
    for m in (65, 69, 72):
        at(x, 0.5 * inst_brass(mtof(m), 0.6, 0.7, rng), 0.27)
    for i, m in enumerate((89, 93, 96, 101)):
        t0 = 0.3 + 0.04 * i
        at(x, 0.12 * glock(n - ns(t0), mtof(m), decay=0.3), t0)
    return lp(x, 9000)


def sfx_error(rng):
    n = ns(0.35)
    x = np.zeros(n)
    for t0, f, d in [(0.0, 311.1, 0.07), (0.09, 233.1, 0.16)]:  # Eb4 -> Bb3 "bonk-bonk"
        m = ns(d + 0.1)
        tt = tvec(m)
        ph = phase_of(f * (1 - 0.06 * tt / (d + 0.1)))
        s = np.sin(ph) + 0.12 * np.sin(3 * ph) + 0.25 * np.sin(2 * ph) * np.exp(-tt / 0.02)
        at(x, s * env_perc(m, 0.003, d * 0.6), t0)
    x += 0.25 * norm(lp(white(n, rng), 400)) * env_perc(n, 0.001, 0.015)
    return lp(x, 4000)


def sfx_spoil(rng):
    n = ns(0.55)
    m = ns(0.38)
    tt = tvec(m)
    ph = phase_of((120 + 200 * np.exp(-tt / 0.12)) * (1 + 0.12 * np.sin(TAU * 16 * tt)))
    s = np.sin(ph) + 0.6 * np.sin(2 * ph) * np.exp(-tt / 0.08) + 0.3 * np.sin(3 * ph) * np.exp(-tt / 0.05)
    s *= env_lin(m, [(0, 0), (0.012, 1), (0.25, 0.6), (0.38, 0)])
    x = pad(s, n)
    for _ in range(6):
        at(x, bubble(loguniform(rng, 150, 400), 0.4), rng.uniform(0.02, 0.3))
    x += 0.25 * norm(bp(white(n, rng), 300, 1400)) * env_perc(n, 0.003, 0.05)
    return lp(x, 3500)


# ---- building / machines --------------------------------------------------------

def sfx_build_place(rng):
    n = ns(0.5)
    x = thump(n, 70, 1.9, tau=0.09, sweep_tau=0.014) + 0.8 * wood(n, 175, rng, decay=0.08, bright=0.7)
    x += 0.4 * norm(lp(white(n, rng), 1500)) * env_perc(n, 0.001, 0.012)
    at(x, 0.25 * wood(n, 320, rng, decay=0.03), 0.055)
    return lp(x, 4000)


def sfx_build_lift(rng):
    n = ns(0.5)
    x = np.zeros(n)
    m = ns(0.22)
    tt = tvec(m)
    rate = 95 + 70 * tt / 0.22 + 10 * np.sin(TAU * 13 * tt)
    cyc = np.floor(np.cumsum(rate) / SR)
    exc = (np.diff(cyc, prepend=0) > 0).astype(float) * rng.uniform(0.5, 1.0, m)
    creak = biquad(exc, "bp", 520, 6) + 0.7 * biquad(exc, "bp", 1150, 7) + 0.4 * biquad(exc, "bp", 2100, 8)
    creak *= env_lin(m, [(0, 0), (0.03, 1), (0.18, 0.8), (0.22, 0)])
    at(x, norm(creak), 0.0)
    m = ns(0.4)
    tt = tvec(m)
    w = sweep(lp(white(m, rng), 3000), "bp", 350 * (1 + 5 * (tt / 0.4) ** 1.5), q=1.0)
    w *= env_lin(m, [(0, 0), (0.22, 1), (0.4, 0)])
    at(x, 0.5 * norm(w), 0.05)
    return lp(x, 7000)


def sfx_construct(rng):
    n = ns(1.25)
    x = np.zeros(n)
    for i, (t0, a) in enumerate([(0.0, 1.0), (0.17, 0.85), (0.34, 0.95), (0.52, 0.8)]):
        m = ns(0.2)
        h = wood(m, 240 * (1 + 0.04 * i), rng, decay=0.04, bright=1.2) + 0.5 * thump(m, 120, 1.5, tau=0.03)
        h += 0.35 * modal(m, [(2650, 1, 0.025), (4100, 0.5, 0.015)])
        at(x, a * h, t0)
    m = ns(0.38)
    tt = tvec(m)
    teeth = (0.5 + 0.5 * np.cos(TAU * 42 * tt)) ** 2
    z = sweep(lp(white(m, rng), 5000), "bp", 1600 + 1800 * tt / 0.38, q=1.4)
    z *= (0.4 + 0.6 * teeth) * env_lin(m, [(0, 0), (0.04, 1), (0.3, 0.9), (0.38, 0)])
    at(x, 0.6 * norm(z), 0.74)
    return lp(x, 6500)


def sfx_trash(rng):
    n = ns(0.75)

    def flap(m):
        y = modal(m, [(240, 1, 0.05), (560, 0.6, 0.035), (1100, 0.4, 0.02), (1850, 0.2, 0.012)])
        return y + 0.5 * thump(m, 110, 1.4, tau=0.03) + 0.2 * click(m, rng, 4000, 0.002)

    x = flap(n)
    at(x, 0.45 * flap(ns(0.3)), 0.13)
    at(x, 0.2 * flap(ns(0.3)), 0.22)
    at(x, 0.45 * norm(grains(n, rng, 70, 0.4, 1000, 4500, amp_tau=0.25)), 0.02)
    return lp(x, 6000)


def sfx_conveyor_loop(rng):
    dur = 2.0
    N = ns(dur)
    t = tvec(N)
    ph = TAU * 100.0 * t
    hum = np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.3 * np.sin(3 * ph)
    whine = np.sin(TAU * 880.0 * t)
    rumble = unit(cfilt(white(N, rng), lo=60, hi=500)) * (0.85 + 0.15 * slow_noise(N, rng, 6))
    clicks = np.zeros(N)
    for k in range(32):  # 16 roller clacks per second, whole pattern per loop
        u = rng.uniform(0.95, 1.05)
        m = ns(0.04)
        c = modal(m, [(1900 * u, 1, 0.006), (2900 * u, 0.5, 0.004)]) + 0.6 * modal(m, [(230, 1, 0.012)])
        a = (1.0, 0.7, 0.85, 0.6)[k % 4] * rng.uniform(0.85, 1.0)
        add_at(clicks, a * c, (k + 0.5) * N / 32 + rng.normal(0, 30), wrap=True)
    for _ in range(20):
        add_at(clicks, 0.25 * modal(ns(0.02), [(loguniform(rng, 1500, 4000), 1, 0.003)]), rng.integers(N), wrap=True)
    x = 0.15 * hum + 0.02 * whine + 0.35 * rumble + 0.6 * clicks
    return cfilt(x, lo=40, hi=7000)


def sfx_grabber(rng):
    n = ns(0.55)
    x = np.zeros(n)
    m = ns(0.24)
    tt = tvec(m)
    pssht = sweep(lp(white(m, rng), 6000), "bp", 4200 - 2200 * tt / 0.24, q=0.8)
    pssht *= env_lin(m, [(0, 0), (0.015, 1), (0.08, 0.7), (0.24, 0)])
    at(x, 0.6 * norm(pssht), 0.0)
    m = ns(0.2)
    clack = modal(m, [(1150, 1, 0.022), (2350, 0.6, 0.014), (3650, 0.3, 0.008)])
    clack += 0.5 * thump(m, 170, 1.4, tau=0.02) + 0.3 * click(m, rng, 5000, 0.0015)
    at(x, clack, 0.2)
    return lp(x, 8000)


def sfx_timer_ring(rng):
    n = ns(1.0)
    x = np.zeros(n)
    rate, dur = 24.0, 0.7
    for i in range(int(dur * rate)):
        t0 = max(0.0, i / rate + rng.normal(0, 0.0015))
        m = n - ns(t0)
        b = modal(m, [(2350, 1, 0.35), (2358, 0.5, 0.3), (5300, 0.25, 0.08), (6600, 0.1, 0.04)])
        b += 0.15 * click(m, rng, 3000, 0.002)
        at(x, rng.uniform(0.75, 1.0) * b, t0)
    return lp(x, 9000)


def sfx_whoosh(rng):
    n = ns(0.4)
    t = tvec(n)
    fc = 300 + 1500 * np.sin(np.pi * np.clip(t / 0.32, 0, 1)) ** 2
    env = env_lin(n, [(0, 0), (0.14, 1), (0.32, 0.15), (0.4, 0)]) ** 1.3
    w = norm(sweep(lp(white(n, rng), 3500), "bp", fc, q=1.1)) * env
    return w + 0.4 * norm(lp(white(n, rng), 250)) * env




# =============================================================================
# Added for 1.0: movement, toss/catch, menus, machines, money, paper, places
# =============================================================================

def sfx_dash(rng):
    """Quick burst of speed: a shoe push-off, a short bright air rip and a
    flutter of apron cloth."""
    n = ns(0.36)
    t = tvec(n)
    push = 0.8 * thump(n, 95, 1.9, tau=0.03, sweep_tau=0.008)
    push += 0.35 * norm(bp(white(n, rng), 1800, 5000)) * env_lin(n, [(0, 0), (0.004, 1), (0.03, 0)])
    fc = 600 + 3400 * np.exp(-t / 0.07)
    rip = norm(sweep(white(n, rng), "bp", fc, q=1.4)) * env_lin(n, [(0, 0), (0.02, 1), (0.12, 0.4), (0.3, 0)])
    flutter = (0.6 + 0.4 * np.sin(TAU * 38 * t)) * norm(bp(white(n, rng), 300, 1500))
    flutter *= env_lin(n, [(0, 0), (0.05, 1), (0.25, 0)])
    return push + 0.6 * rip + 0.15 * flutter


def sfx_toss(rng):
    """An item thrown to a teammate: hand flick, then a rising 'fwip' as it
    flies (band sweep with a little spin flutter)."""
    n = ns(0.42)
    t = tvec(n)
    flick = 0.35 * norm(bp(white(n, rng), 900, 3000)) * env_perc(n, 0.001, 0.01)
    fc = 500 * (1 + 4 * smoothstep(t / 0.3))
    air = norm(sweep(white(n, rng), "bp", fc, q=1.6))
    air *= env_lin(n, [(0, 0), (0.06, 0.6), (0.24, 1), (0.42, 0)]) ** 1.4
    spin = 0.5 + 0.5 * np.sin(TAU * (16 + 14 * t / 0.42) * t)
    return flick + 0.7 * air * (0.7 + 0.3 * spin)


def sfx_catch(rng):
    """A clean catch: palm slap, item knock in the hand, short grip rustle."""
    n = ns(0.25)
    slap = norm(bp(white(n, rng), 600, 3500)) * env_perc(n, 0.0004, 0.008)
    slap += 0.7 * thump(n, 140, 1.5, tau=0.025)
    knock = wood(n, 480 * vary(rng, 0.06), rng, decay=0.03)
    x = 0.8 * slap
    at(x, 0.5 * knock, 0.004)
    grip = norm(bp(white(n, rng), 1500, 5000)) * env_lin(n, [(0, 0), (0.03, 0), (0.05, 1), (0.12, 0)])
    return body(x + 0.12 * grip, rng, size=0.8, mix=0.18)


def sfx_ui_move(rng):
    """Menu focus moving one step: a very short, soft wooden tick."""
    n = ns(0.06)
    t = tvec(n)
    x = np.sin(TAU * 1750 * t) * env_perc(n, 0.0006, 0.007)
    x += 0.5 * np.sin(TAU * 880 * t) * env_perc(n, 0.0006, 0.01)
    return lp(x + 0.1 * click(n, rng, 4000, 0.0006), 6000)


def sfx_ui_tab(rng):
    """Switching tabs: a soft paper-card flick plus a low tick."""
    n = ns(0.14)
    flick = norm(bp(white(n, rng), 1500, 6000)) * env_lin(n, [(0, 0), (0.005, 1), (0.04, 0.2), (0.07, 0)])
    x = 0.4 * flick
    at(x, 0.8 * _blips([(0.0, 1046.5, 0.025, 1.0)], ns(0.1)), 0.02)
    return lp(x, 8000)


def sfx_rebind_listen(rng):
    """'Press a key now': two soft rising notes with a gentle tremolo tail."""
    n = ns(0.45)
    x = _blips([(0.0, 659.3, 0.05, 0.7), (0.08, 987.8, 0.14, 1.0)], n, harm=(1.0, 0.15, 0.05))
    t = tvec(n)
    return lp(x * (0.85 + 0.15 * np.sin(TAU * 12 * t)), 6000)


def sfx_rebind_done(rng):
    """Binding saved: a small latch click and a settled major third."""
    n = ns(0.4)
    x = pad(0.5 * modal(ns(0.04), [(2400, 1, 0.004), (3700, 0.5, 0.003)]), n)
    at(x, _blips([(0.0, 987.8, 0.06, 0.8), (0.07, 1244.5, 0.12, 1.0)], ns(0.33)), 0.03)
    return lp(x, 8000)


def sfx_arm_move(rng):
    """Robot arm swinging: small servo whine rising then falling, gear
    texture and a soft end-stop knock."""
    n = ns(0.5)
    t = tvec(n)
    f = 420 + 380 * np.sin(np.pi * np.clip(t / 0.38, 0, 1))
    ph = phase_of(f)
    whine = np.sin(ph) + 0.35 * np.sin(2 * ph) + 0.15 * np.sin(3 * ph)
    whine *= env_lin(n, [(0, 0), (0.03, 1), (0.34, 0.8), (0.4, 0)])
    teeth = (0.5 + 0.5 * np.sin(phase_of(f * 0.25))) ** 6
    gears = norm(bp(white(n, rng), 1500, 5000)) * teeth * env_lin(n, [(0, 0), (0.03, 1), (0.38, 0.6), (0.4, 0)])
    x = 0.3 * whine + 0.18 * gears
    at(x, 0.5 * metal(ns(0.1), 720, rng, decay=0.02) + 0.4 * thump(ns(0.1), 150, 1.3, tau=0.02), 0.39)
    return lp(x, 7000)


def sfx_hopper_drop(rng):
    """Items tumbling into a sheet-metal hopper: a few knocks on a hollow
    bin with a short metallic boom."""
    n = ns(0.8)
    x = np.zeros(n)
    t0 = 0.0
    for k in range(int(rng.integers(4, 7))):
        a = rng.uniform(0.4, 1.0) * (0.85 ** k)
        f = rng.uniform(380, 700)
        hit = pad(0.6 * wood(ns(0.15), f, rng, decay=0.03), ns(0.3)) + 0.35 * metal(ns(0.3), f * 1.9, rng, decay=0.07)
        at(x, a * hit, t0)
        t0 += rng.uniform(0.025, 0.07)
    x += 0.35 * modal(n, [(155, 1, 0.12), (319, 0.5, 0.08), (505, 0.3, 0.05), (790, 0.15, 0.03)])
    return body(lp(x, 7000), rng, size=1.1, mix=0.2)


def sfx_splitter_flip(rng):
    """A splitter's flap changing side: a quick plastic-metal clack."""
    n = ns(0.2)
    x = modal(n, [(1450, 1, 0.014), (2900, 0.5, 0.009), (4400, 0.25, 0.005)])
    x += 0.5 * thump(n, 210, 1.3, tau=0.012) + 0.2 * click(n, rng, 6000, 0.001)
    at(x, 0.35 * modal(ns(0.06), [(1700, 1, 0.008)]), 0.035)
    return body(lp(x, 8000), rng, size=0.7, mix=0.15)


def sfx_sorter_route(rng):
    """A sorter's gate pushing an item aside: short pneumatic 'tsk' and a
    soft paddle knock."""
    n = ns(0.3)
    t = tvec(n)
    hiss = norm(sweep(white(n, rng), "bp", 5200 - 2500 * t / 0.3, q=1.0))
    hiss *= env_lin(n, [(0, 0), (0.005, 1), (0.06, 0.25), (0.1, 0)])
    x = 0.35 * hiss
    at(x, 0.7 * wood(ns(0.15), 610, rng, decay=0.02) + 0.3 * thump(ns(0.15), 170, 1.3, tau=0.015), 0.045)
    return body(lp(x, 9000), rng, size=0.7, mix=0.15)


def _hinge(rng, dur, f0, f1):
    m = ns(dur)
    tt = tvec(m)
    rate = f0 + (f1 - f0) * tt / dur
    cyc = np.floor(np.cumsum(rate) / SR)
    exc = (np.diff(cyc, prepend=0) > 0).astype(float) * rng.uniform(0.5, 1.0, m)
    c = biquad(exc, "bp", 900, 8) + 0.7 * biquad(exc, "bp", 1900, 9) + 0.3 * biquad(exc, "bp", 3300, 10)
    return norm(c) * env_lin(m, [(0, 0), (0.03, 1), (dur - 0.04, 0.8), (dur, 0)])


def sfx_hatch_open(rng):
    """Service hatch / airlock door opening: latch release, short hinge
    creak, a hollow metal knock as it swings open."""
    n = ns(0.75)
    x = np.zeros(n)
    at(x, 0.6 * metal(ns(0.15), 1800, rng, decay=0.015) + 0.3 * click(ns(0.15), rng, 5000, 0.002), 0.0)
    at(x, 0.35 * _hinge(rng, 0.28, 60, 120), 0.05)
    at(x, 0.55 * metal(ns(0.4), 260, rng, decay=0.09) + 0.4 * thump(ns(0.4), 95, 1.5, tau=0.05), 0.33)
    return body(lp(x, 7000), rng, size=1.2, mix=0.25)


def sfx_hatch_close(rng):
    """Hatch closing: a short swing, a solid slam and the latch catching."""
    n = ns(0.6)
    swing = norm(bp(white(n, rng), 300, 1400)) * env_lin(n, [(0, 0), (0.1, 0.4), (0.14, 0)])
    x = 0.2 * swing
    at(x, 0.8 * thump(ns(0.4), 85, 1.8, tau=0.06) + 0.5 * metal(ns(0.4), 300, rng, decay=0.08), 0.13)
    at(x, 0.4 * metal(ns(0.1), 2100, rng, decay=0.012), 0.2)
    return body(lp(x, 7000), rng, size=1.2, mix=0.25)


def sfx_jam(rng):
    """A machine jamming: the motor strains and stutters, gears grind, then
    a hard clunk as it stalls.  Meant to be noticed across the kitchen."""
    n = ns(1.0)
    t = tvec(n)
    f = 110 * (1 - 0.45 * smoothstep(t / 0.55)) * (1 + 0.06 * np.sin(TAU * 13 * t))
    ph = phase_of(f)
    motor = sum(np.sin(k * ph) / k for k in range(1, 10))
    stutter = 0.55 + 0.45 * (np.sin(TAU * (9 + 6 * t) * t) > 0)
    motor = lp(motor * stutter, 2500) * env_lin(n, [(0, 0), (0.02, 1), (0.55, 0.9), (0.6, 0)])
    grind = norm(bp(white(n, rng), 900, 4500)) * (0.5 + 0.5 * np.abs(np.sin(TAU * 31 * t)))
    grind *= env_lin(n, [(0, 0), (0.05, 0.8), (0.5, 1), (0.6, 0)])
    x = 0.35 * norm(motor) + 0.3 * grind
    at(x, 0.9 * thump(ns(0.4), 60, 2.0, tau=0.08) + 0.6 * metal(ns(0.4), 340, rng, decay=0.07), 0.58)
    return body(lp(x, 8000), rng, size=1.0, mix=0.2)


def sfx_unjam(rng):
    """Jam cleared: a lever ratchet, a release clunk and the motor spinning
    back up."""
    n = ns(0.95)
    x = np.zeros(n)
    at(x, 0.6 * _ratchet(rng, 0.22, 24), 0.0)
    at(x, 0.7 * thump(ns(0.3), 80, 1.6, tau=0.05) + 0.5 * metal(ns(0.3), 560, rng, decay=0.05), 0.26)
    m = ns(0.6)
    tt = tvec(m)
    ph = phase_of(55 + 120 * smoothstep(tt / 0.45))
    spin = sum(np.sin(k * ph) / k ** 1.2 for k in range(1, 9))
    at(x, 0.35 * norm(lp(spin, 2200)) * env_lin(m, [(0, 0), (0.05, 1), (0.45, 0.8), (0.6, 0)]), 0.32)
    return lp(x, 8000)


def sfx_milestone(rng):
    """A milestone reached: a bright cascade of chime bars over a warm
    major chord (distinct from the brassy reputation 'level_up')."""
    n = ns(2.0)
    x = np.zeros(n)
    for i, m in enumerate((79, 84, 88, 91, 96)):  # G5 C6 E6 G6 C7
        t0 = 0.07 * i
        at(x, (0.5 + 0.1 * i) * glock(n - ns(t0), mtof(m), decay=0.7), t0)
    for m in (60, 64, 67, 72, 76):
        at(x, 0.25 * inst_vibes(mtof(m), 1.3, 0.6, rng), 0.3 + 0.004 * rng.random())
    at(x, 0.3 * small_bell(n - ns(0.33), mtof(96), decay=0.6), 0.33)
    return lp(x, 10000)


def _stamp(rng):
    m = ns(0.3)
    s = 0.8 * thump(m, 110, 1.7, tau=0.04) + 0.6 * wood(m, 260, rng, decay=0.04)
    s += 0.3 * norm(bp(white(m, rng), 800, 4000)) * env_perc(m, 0.0005, 0.01)
    return s


def _paper(rng, dur, lo=1500, hi=7500, density=900):
    m = ns(dur)
    tt = tvec(m)
    crisp = grains(m, rng, int(density * dur), dur, lo, hi, gdur=(0.001, 0.004))
    crisp = norm(crisp) * (0.4 + 0.6 * np.abs(slow_noise(m, rng, 18)))
    return crisp * np.sin(np.pi * np.clip(tt / dur, 0, 1)) ** 0.6


def sfx_rent_paid(rng):
    """Rent paid: paper slip, a rubber 'PAID' stamp, coins sliding away."""
    n = ns(1.0)
    x = np.zeros(n)
    at(x, 0.35 * _paper(rng, 0.18), 0.0)
    at(x, _stamp(rng), 0.2)
    for k in range(5):
        c = modal(ns(0.2), [(2700 * vary(rng, 0.05), 1, 0.06), (3970, 0.4, 0.04)])
        at(x, 0.22 * (0.8 ** k) * c, 0.42 + 0.05 * k + 0.01 * rng.random())
    return body(lp(x, 9000), rng, size=1.0, mix=0.2)


def sfx_loan_taken(rng):
    """A loan signed: pen scribble, a bundle of notes counted out, and the
    register drawer shutting."""
    n = ns(1.2)
    x = np.zeros(n)
    m = ns(0.3)
    tt = tvec(m)
    scrib = norm(bp(white(m, rng), 2000, 6000)) * (0.5 + 0.5 * np.abs(np.sin(TAU * 11 * tt)))
    at(x, 0.25 * scrib * np.sin(np.pi * tt / 0.3), 0.0)
    for k in range(6):
        at(x, 0.3 * _paper(rng, 0.05, 1200, 6000, 1500), 0.34 + 0.06 * k)
    at(x, 0.6 * thump(ns(0.2), 130, 1.4, tau=0.03) + 0.4 * wood(ns(0.2), 600, rng, decay=0.02), 0.75)
    at(x, 0.3 * small_bell(ns(0.4), 2217.5, decay=0.3), 0.77)
    return body(lp(x, 9000), rng, size=1.0, mix=0.2)


def sfx_loan_repaid(rng):
    """Loan cleared: stamp, then a bright rising three-note 'all square'."""
    n = ns(1.1)
    x = np.zeros(n)
    at(x, _stamp(rng), 0.0)
    for i, m in enumerate((76, 79, 84)):
        at(x, 0.5 * glock(n - ns(0.18 + 0.08 * i), mtof(m), decay=0.4), 0.18 + 0.08 * i)
    return lp(x, 10000)


def sfx_paper_open(rng):
    """The Morning Paper unfolding: two crisp newsprint snaps and rustle."""
    n = ns(0.75)
    x = np.zeros(n)
    at(x, 0.6 * _paper(rng, 0.25), 0.0)
    m = ns(0.05)
    snap = norm(bp(white(m, rng), 1200, 6000)) * env_perc(m, 0.0005, 0.006)
    at(x, 0.7 * snap, 0.2)
    at(x, 0.5 * _paper(rng, 0.3, 1000, 6000), 0.28)
    at(x, 0.5 * snap, 0.55)
    return body(lp(x, 9000), rng, size=0.9, mix=0.15)


def sfx_paper_page(rng):
    """Turning a page of the paper."""
    n = ns(0.4)
    x = 0.7 * pad(_paper(rng, 0.28, 1200, 7000), n)
    m = ns(0.05)
    at(x, 0.4 * norm(bp(white(m, rng), 1000, 5000)) * env_perc(m, 0.0005, 0.008), 0.24)
    return lp(x, 9000)


def sfx_shutter_close(rng):
    """A restaurant closing its doors for good: a roller shutter rattling
    down, a heavy bottom thud and a padlock click."""
    n = ns(1.8)
    x = np.zeros(n)
    m = ns(1.1)
    tt = tvec(m)
    rate = 26 + 10 * tt / 1.1
    cyc = np.floor(np.cumsum(rate) / SR)
    exc = (np.diff(cyc, prepend=0) > 0).astype(float)
    slats = np.zeros(m)
    for f, g in ((430, 1.0), (910, 0.6), (1650, 0.35), (2900, 0.15)):
        slats += g * biquad(exc * rng.uniform(0.6, 1.0, m), "bp", f * vary(rng, 0.03), 12)
    slats = norm(slats) * env_lin(m, [(0, 0), (0.05, 1), (1.0, 0.9), (1.1, 0.6)])
    rumble = norm(lp(white(m, rng), 300)) * env_lin(m, [(0, 0), (0.1, 1), (1.1, 0.8)])
    at(x, 0.5 * slats + 0.25 * rumble, 0.0)
    at(x, 0.9 * thump(ns(0.5), 62, 2.0, tau=0.1) + 0.6 * metal(ns(0.5), 210, rng, decay=0.1), 1.1)
    at(x, 0.35 * metal(ns(0.1), 2600, rng, decay=0.01) + 0.2 * click(ns(0.1), rng, 6000, 0.001), 1.5)
    return body(lp(x, 7000), rng, size=1.6, mix=0.3)


# ---- place ambiences and extra loops -----------------------------------------

def sfx_rain_loop(rng):
    """Rain on the shop window and awning: a soft noise bed plus thousands
    of tiny drop ticks and the odd heavier drip, built circularly."""
    dur = 4.0
    N = ns(dur)
    bed = unit(cfilt(colored(N, rng, -2.0), lo=400, hi=7000)) * (0.85 + 0.15 * slow_noise(N, rng, 0.8))
    drops = np.zeros(N)
    m = ns(0.006)
    tm = tvec(m)
    for _ in range(int(dur * 450)):
        f = loguniform(rng, 2500, 9000)
        add_at(drops, np.sin(TAU * f * tm) * np.exp(-tm / 0.0012) * rng.exponential(0.4), rng.integers(N), wrap=True)
    drips = np.zeros(N)
    for _ in range(int(dur * 5)):
        add_at(drips, bubble(loguniform(rng, 700, 1800), rng.uniform(0.3, 0.8)), rng.integers(N), wrap=True)
    low = unit(cfilt(white(N, rng), lo=80, hi=400))
    x = 0.4 * bed + 0.2 * unit(drops) + 0.25 * drips + 0.1 * low
    return cfilt(x, lo=60, hi=9000, order=3)


def sfx_train_rumble_loop(rng):
    """Inside a moving dining car: a low body rumble, wheel 'clickety-clack'
    over rail joints (two bogies) and a faint wind."""
    dur = 3.2  # two rail lengths at this speed
    N = ns(dur)
    rumble = unit(cfilt(colored(N, rng, -6), lo=25, hi=220)) * (0.85 + 0.15 * slow_noise(N, rng, 1.5))
    clack = np.zeros(N)
    for rail in range(2):
        base = rail * dur / 2
        for o, a in ((0.0, 1.0), (0.11, 0.8), (0.95, 0.9), (1.06, 0.75)):
            m = ns(0.12)
            hit = 0.8 * thump(m, 75 * vary(rng, 0.04), 1.6, tau=0.03) + 0.4 * metal(m, 540 * vary(rng, 0.03), rng, decay=0.025)
            add_at(clack, a * hit, (base + o + rng.normal(0, 0.003)) * SR, wrap=True)
    wind = unit(cfilt(white(N, rng), lo=300, hi=1800)) * (0.7 + 0.3 * slow_noise(N, rng, 0.6))
    x = 0.55 * rumble + 0.25 * clack / (np.std(clack) + 1e-9) + 0.12 * wind
    return cfilt(x, lo=25, hi=6000)


def sfx_station_hum_loop(rng):
    """Orbital station interior: life-support drone, air-scrubber hiss with
    a slow breath, and a faint electrical shimmer (whole periods: seamless)."""
    dur = 6.0
    N = ns(dur)
    t = tvec(N)
    drone = np.zeros(N)
    for f, a in ((55.0, 1.0), (110.0, 0.5), (165.0, 0.18), (220.0, 0.25), (82.5, 0.3)):
        fq = round(f * dur) / dur
        drone += a * np.sin(TAU * fq * t + rng.uniform(0, TAU))
    drone *= 0.9 + 0.1 * np.sin(TAU * t / dur)  # one slow swell per loop
    air = unit(cfilt(colored(N, rng, -3), lo=500, hi=5000)) * (0.75 + 0.25 * np.sin(TAU * 2 * t / dur + 1.0))
    shimmer = np.zeros(N)
    for f in (1760.0, 2637.0):
        fq = round(f * dur) / dur
        shimmer += np.sin(TAU * fq * t) * (0.5 + 0.5 * np.sin(TAU * 3 * t / dur + rng.uniform(0, TAU)))
    x = 0.5 * unit(drone) + 0.25 * air + 0.015 * shimmer
    return cfilt(x, lo=35, hi=7000)


def sfx_oven_loop(rng):
    """Oven running: gas burner roar, a convection fan with blade rate and a
    tick of metal expanding now and then."""
    dur = 3.0
    N = ns(dur)
    t = tvec(N)
    roar = unit(cfilt(colored(N, rng, -4.5), lo=90, hi=900)) * (0.85 + 0.15 * slow_noise(N, rng, 3))
    blade = round(46 * dur) / dur
    fan = unit(cfilt(white(N, rng), lo=200, hi=1200)) * (0.75 + 0.25 * np.sin(TAU * blade * t))
    hum = np.sin(TAU * 100 * t) + 0.3 * np.sin(TAU * 200 * t)
    ticks = np.zeros(N)
    for _ in range(3):
        add_at(ticks, metal(ns(0.08), loguniform(rng, 1800, 3200), rng, decay=0.01), rng.integers(N), wrap=True)
    x = 0.45 * roar + 0.25 * fan + 0.04 * hum + 0.2 * ticks
    return cfilt(x, lo=50, hi=5000)


# =============================================================================
# Registry
# =============================================================================
# cat: loudness category (see LOUDNESS in generate_audio.py).
# variants: render name_1..name_N with different seeds; the game picks one.

def _v(fn, cat, variants=0, **kw):
    return dict(fn=fn, cat=cat, variants=variants, **kw)


def _b(fn, size, mix):
    """Wrap an older dry generator with the shared room body."""
    return lambda r: body(fn(r), r, size, mix)


SFX = {
    # handling (most frequent: several variants each)
    "footstep": _v(footstep, "soft", 4),
    "pickup": _v(sfx_pickup, "handling", 4),
    "putdown": _v(sfx_putdown, "handling", 4),
    "chop": _v(chop, "handling", 4),
    "coin": _v(sfx_coin, "handling", 4),
    "dish_clink": _v(_b(sfx_dish_clink, 0.9, 0.15), "handling", 3),
    "drop_heavy": _v(_b(sfx_drop_heavy, 1.3, 0.25), "handling"),
    "crate_take": _v(_b(sfx_crate_take, 0.9, 0.2), "handling"),
    "dish_stack": _v(_b(sfx_dish_stack, 1.0, 0.2), "handling"),
    "trash": _v(_b(sfx_trash, 1.0, 0.2), "handling"),
    "catch": _v(sfx_catch, "handling"),
    "dash": _v(sfx_dash, "handling"),
    "toss": _v(sfx_toss, "handling"),
    "whoosh": _v(sfx_whoosh, "handling"),
    "splash": _v(sfx_splash, "handling"),
    "glass_break": _v(_b(sfx_glass_break, 1.2, 0.25), "handling"),
    "spoil": _v(sfx_spoil, "handling"),
    "serve": _v(_b(sfx_serve, 1.0, 0.18), "handling"),
    "fridge_open": _v(sfx_fridge_open, "handling"),
    "fridge_close": _v(_b(sfx_fridge_close, 1.2, 0.2), "handling"),
    # kitchen events
    "ding": _v(sfx_ding, "event"),
    "coffee_done": _v(sfx_coffee_done, "event"),
    "dishwasher_done": _v(sfx_dishwasher_done, "event"),
    "door_bell": _v(sfx_door_bell, "event"),
    "cash_register": _v(sfx_cash_register, "event"),
    "order_ready": _v(sfx_order_ready, "event"),
    "customer_happy": _v(sfx_customer_happy, "voice"),
    "customer_angry": _v(sfx_customer_angry, "voice"),
    "truck_beep": _v(sfx_truck_beep, "event"),
    "truck_horn": _v(sfx_truck_horn, "event"),
    "ping": _v(sfx_ping, "event"),
    # alerts
    "timer_ring": _v(sfx_timer_ring, "alert"),
    "burn_warning": _v(sfx_burn_warning, "alert"),
    "breakdown": _v(sfx_breakdown, "alert"),
    "jam": _v(sfx_jam, "alert"),
    # machines and building
    "repair_done": _v(sfx_repair_done, "event"),
    "unjam": _v(sfx_unjam, "machine"),
    "build_place": _v(_b(sfx_build_place, 1.3, 0.25), "handling"),
    "build_lift": _v(sfx_build_lift, "handling"),
    "construct": _v(_b(sfx_construct, 1.3, 0.22), "handling"),
    "grabber": _v(_b(sfx_grabber, 0.8, 0.15), "machine"),
    "arm_move": _v(sfx_arm_move, "machine"),
    "hopper_drop": _v(sfx_hopper_drop, "machine"),
    "splitter_flip": _v(sfx_splitter_flip, "machine"),
    "sorter_route": _v(sfx_sorter_route, "machine"),
    "hatch_open": _v(sfx_hatch_open, "machine"),
    "hatch_close": _v(sfx_hatch_close, "machine"),
    # UI
    "ui_click": _v(sfx_ui_click, "ui"),
    "ui_hover": _v(sfx_ui_hover, "ui_soft"),
    "ui_move": _v(sfx_ui_move, "ui_soft"),
    "ui_tab": _v(sfx_ui_tab, "ui"),
    "ui_confirm": _v(sfx_ui_confirm, "ui"),
    "ui_back": _v(sfx_ui_back, "ui"),
    "error": _v(sfx_error, "ui"),
    "money_spend": _v(sfx_money_spend, "ui"),
    "rebind_listen": _v(sfx_rebind_listen, "ui"),
    "rebind_done": _v(sfx_rebind_done, "ui"),
    "paper_open": _v(sfx_paper_open, "ui"),
    "paper_page": _v(sfx_paper_page, "ui"),
    # stings / progress / money
    "open_sign": _v(sfx_open_sign, "sting"),
    "day_end": _v(sfx_day_end, "sting"),
    "level_up": _v(sfx_level_up, "sting"),
    "milestone": _v(sfx_milestone, "sting"),
    "rent_paid": _v(sfx_rent_paid, "event"),
    "loan_taken": _v(sfx_loan_taken, "event"),
    "loan_repaid": _v(sfx_loan_repaid, "event"),
    "shutter_close": _v(sfx_shutter_close, "event"),
    # loops (seamless)
    "sizzle_loop": _v(sfx_sizzle_loop, "loop"),
    "fryer_loop": _v(sfx_fryer_loop, "loop"),
    "oven_loop": _v(sfx_oven_loop, "loop"),
    "coffee_brew_loop": _v(sfx_coffee_brew_loop, "loop"),
    "wash_loop": _v(sfx_wash_loop, "loop"),
    "dishwasher_loop": _v(sfx_dishwasher_loop, "loop"),
    "conveyor_loop": _v(sfx_conveyor_loop, "loop"),
    "fire_loop": _v(sfx_fire_loop, "loop"),
    "extinguisher_loop": _v(sfx_extinguisher_loop, "loop"),
    "repair_loop": _v(sfx_repair_loop, "loop"),
    "mop_loop": _v(sfx_mop_loop, "loop"),
    "truck_engine_loop": _v(sfx_truck_engine_loop, "loop"),
    "alarm_loop": _v(sfx_alarm_loop, "loop_alert"),
    "crowd_loop": _v(sfx_crowd_loop, "ambience"),
    "rain_loop": _v(sfx_rain_loop, "ambience"),
    "train_rumble_loop": _v(sfx_train_rumble_loop, "ambience"),
    "station_hum_loop": _v(sfx_station_hum_loop, "ambience"),
}


def sfx_files():
    """(file name, registry key, variant index) for every WAV to write."""
    out = []
    for key, spec in SFX.items():
        if spec["variants"]:
            out += [(f"{key}_{i}", key, i) for i in range(1, spec["variants"] + 1)]
        else:
            out.append((key, key, 0))
    return out
