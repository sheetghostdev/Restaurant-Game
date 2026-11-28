#!/usr/bin/env python3
"""Synthesizes every sound effect and all music for "Mise en Chaos".

Run from the repository root::

    python3 tools/audio/generate_audio.py              # everything, then the checker
    python3 tools/audio/generate_audio.py --sfx        # only sound effects
    python3 tools/audio/generate_audio.py --music      # only music
    python3 tools/audio/generate_audio.py --only chop,street   # some assets
    python3 tools/audio/generate_audio.py --list       # asset names

Requirements: Python 3.9+, numpy, scipy, and ffmpeg with libvorbis.

Pipeline per sound effect: synthesize (``sfx_defs.py``) -> remove DC and
sub-sonic rumble -> trim the tail -> click-free fades (one-shots) ->
normalize to the loudness target of its category -> true-peak limit to
-1.5 dBTP -> 16-bit mono WAV.  Loops are processed circularly so the seam
stays intact.  Music (``music_defs.py``) is balanced by loudness and
written as Ogg Vorbis.  All randomness is seeded: output is reproducible.
"""
from __future__ import annotations

import argparse
import sys
import time
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import numpy as np  # noqa: E402
from scipy.ndimage import maximum_filter1d  # noqa: E402

import loudness  # noqa: E402
from synth import (SR, MUSIC_DIR, SFX_DIR, cfilt, dbg, ns, trim_tail, write_ogg,  # noqa: E402
                   write_wav, _DC_SOS, sps)
import sfx_defs  # noqa: E402
import music_defs  # noqa: E402

# Loudness targets in LUFS.  One-shots are measured as their maximum
# momentary (400 ms) loudness, loops as integrated loudness over the loop.
# Mono files; the callers' own volume_db offsets apply on top.
LOUDNESS = {
    "soft": -24.0,       # footsteps (also played at -14 dB by the player)
    "ui_soft": -27.0,    # hover / focus ticks
    "ui": -21.0,         # clicks, confirms, paper
    "handling": -19.0,   # pick up, put down, chop, coins, impacts
    "machine": -20.0,    # belts, arms, hoppers, splitters, sorters, hatches
    "voice": -17.0,      # customer reactions
    "event": -16.0,      # dings, bells, register, ping
    "alert": -15.0,      # burning, breakdown, jam, kitchen timer
    "sting": -15.0,      # open sign, day end, level up, milestone
    "loop": -20.0,       # cooking and machine loops (integrated)
    "loop_alert": -16.0,  # fire alarm (integrated)
    "ambience": -24.0,   # crowd, rain, train, station (integrated)
}
TRUE_PEAK = -1.5    # dBTP ceiling written into every file (checker requires < -1.0)
MAX_GR = 6.0        # most peak limiting a one-shot may get on its way to the target
MUSIC_QUALITY = 4   # libvorbis quality for loops (~128 kb/s stereo)
STING_QUALITY = 5


def limit(x, ceiling_db=TRUE_PEAK, circular=False):
    """Look-ahead peak limiter (gain computed on the 4x oversampled signal,
    1.5 ms attack ramp, 60 ms release).  Circular mode keeps loops seamless."""
    x = np.asarray(x, float)
    thr = dbg(ceiling_db - 0.3)
    n = len(x)
    src = np.concatenate([x, x]) if circular else x
    up = np.abs(sps.resample_poly(src, 4, 1))
    env = up.reshape(-1, 4).max(axis=1)
    la = ns(0.0015)
    env = maximum_filter1d(env, 2 * la + 1)
    r = 1.0 - np.minimum(1.0, thr / np.maximum(env, 1e-12))  # required reduction, held +-1.5 ms
    a = float(np.exp(-1.0 / (0.06 * SR)))
    rs = np.empty_like(r)
    prev = 0.0
    for i, v in enumerate(r):  # peak follower: instant attack (pre-held), smooth release
        prev = v if v > prev * a else prev * a
        rs[i] = prev
    rs = np.convolve(rs, np.ones(la) / la, mode="same")  # round the attack corner
    y = src * (1.0 - rs)
    if circular:
        y = y[n:]
    return y


def finalize_sfx(x, cat, is_loop):
    x = np.asarray(x, float)
    if is_loop:
        x = cfilt(x, lo=22.0, order=2)
        cur = loudness.integrated(x, circular=True)
    else:
        x = sps.sosfilt(_DC_SOS, x)
        x = trim_tail(x, -62.0)
        fi = min(ns(0.0015), len(x) // 4)
        fo = min(ns(0.012), len(x) // 3)
        if fi > 1:
            x[:fi] *= np.sin(np.linspace(0, np.pi / 2, fi)) ** 2
        if fo > 1:
            x[-fo:] *= np.cos(np.linspace(0, np.pi / 2, fo)) ** 2
        cur = loudness.momentary_max(x)
    meas = (lambda y: loudness.integrated(y, circular=True)) if is_loop else loudness.momentary_max
    target = LOUDNESS[cat]
    pk = TRUE_PEAK - loudness.true_peak_db(x)  # gain that puts the true peak on the ceiling
    want = target - cur                          # gain that hits the loudness target
    if want <= pk:
        x = x * dbg(want)
    else:
        # Too peaky to reach the target by gain alone: drive into the limiter,
        # but never by more than MAX_GR dB (transients keep their snap).  What
        # still falls short stays "peak-bound" and the checker says so.
        drive = pk
        y = x * dbg(pk)
        for _ in range(6):
            drive = min(drive + (target - meas(y)), pk + MAX_GR)
            y = limit(x * dbg(drive), TRUE_PEAK, circular=is_loop)
            if meas(y) >= target - 0.2 or drive >= pk + MAX_GR - 1e-6:
                break
        if meas(y) > target:
            y = y * dbg(target - meas(y))
        x = y
    if loudness.true_peak_db(x) >= TRUE_PEAK + 0.2:  # stubborn inter-sample peaks: plain gain
        x = x * dbg(TRUE_PEAK - loudness.true_peak_db(x))
    if not is_loop:
        x -= np.mean(x) * np.hanning(len(x)) / max(np.mean(np.hanning(len(x))), 1e-9)
        x[0] = 0.0
        x[-1] = 0.0
    return x


VARIANT_SPREAD = 1.0  # LU: variants of one sound may differ by at most this much


def build_sfx(key, fnames):
    """Render one registry entry (all its variants).  Variants are levelled
    together: none is more than VARIANT_SPREAD LU louder than the quietest,
    so the random pick never makes one chop jump out."""
    spec = sfx_defs.SFX[key]
    is_loop = key.endswith("_loop")
    outs = []
    for fname in fnames:
        rng = np.random.default_rng(zlib.crc32(fname.encode()))
        outs.append(finalize_sfx(spec["fn"](rng), spec["cat"], is_loop))
    if len(outs) > 1 and not is_loop:
        lv = [loudness.momentary_max(x) for x in outs]
        cap = min(lv) + VARIANT_SPREAD
        outs = [x * dbg(min(0.0, cap - l)) for x, l in zip(outs, lv)]
    for fname, x in zip(fnames, outs):
        write_wav(SFX_DIR / f"{fname}.wav", x)
    return [len(x) / SR for x in outs]


def build_music(names):
    """names: subset of music_defs.music_files(). Sets render all three stems."""
    t_all = {}
    for s, (fn, bpm, key, _) in music_defs.SETS.items():
        want = [f"{s}_{k}" for k in ("base", "groove", "rush")]
        if not any(w in names for w in want):
            continue
        t0 = time.time()
        song, stems = fn()
        for k, v in stems.items():
            write_ogg(MUSIC_DIR / f"{s}_{k}.ogg", v, MUSIC_QUALITY)
        full = sum(stems.values())
        print(f"  music {s:10s} {song.N / SR:6.2f}s  {song.bars} bars @ {bpm} BPM ({key})  "
              f"full mix {loudness.integrated(full, True):6.1f} LUFS  tp {loudness.true_peak_db(full):5.1f}  "
              f"[{time.time() - t0:.0f}s]")
        t_all[s] = song.N / SR
    for name, (fn, is_loop) in music_defs.THEMES.items():
        if name not in names:
            continue
        t0 = time.time()
        song, x = fn()
        write_ogg(MUSIC_DIR / f"{name}.ogg", x, MUSIC_QUALITY if is_loop else STING_QUALITY)
        print(f"  music {name:16s} {x.shape[1] / SR:6.2f}s  "
              f"{loudness.integrated(x, is_loop):6.1f} LUFS  tp {loudness.true_peak_db(x):5.1f}  [{time.time() - t0:.0f}s]")
        t_all[name] = x.shape[1] / SR
    return t_all


def clean_stale():
    """Remove generated files that are no longer in the registry (and
    their Godot .import side files)."""
    keep_sfx = {f for f, _, _ in sfx_defs.sfx_files()}
    keep_mus = set(music_defs.music_files())
    for d, keep, ext in ((SFX_DIR, keep_sfx, ".wav"), (MUSIC_DIR, keep_mus, ".ogg")):
        for p in d.glob(f"*{ext}"):
            if p.stem not in keep:
                print(f"  remove stale {p.relative_to(HERE.parents[1])}")
                p.unlink()
                imp = p.with_name(p.name + ".import")
                if imp.exists():
                    imp.unlink()


def fix_imports():
    """Godot writes a .import file per audio file on import.  Set the loop
    flags there so the game does not depend on runtime patching: *_loop WAVs
    loop forward over the whole file, music loops loop, stings do not.
    Run after `tools/dev/gd.sh import`; files without a .import are skipped."""
    changed = 0
    for p in SFX_DIR.glob("*.wav.import"):
        want = "2" if p.name.split(".")[0].endswith("_loop") else "0"
        txt = p.read_text()
        new = "\n".join(("edit/loop_mode=" + want) if ln.startswith("edit/loop_mode=") else ln
                        for ln in txt.split("\n"))
        if new != txt:
            p.write_text(new)
            changed += 1
    for p in MUSIC_DIR.glob("*.ogg.import"):
        want = "false" if p.name.startswith("sting_") else "true"
        txt = p.read_text()
        new = "\n".join(("loop=" + want) if ln.startswith("loop=") else ln for ln in txt.split("\n"))
        if new != txt:
            p.write_text(new)
            changed += 1
    print(f"  .import loop flags updated: {changed} file(s)")
    return changed


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--sfx", action="store_true", help="only sound effects")
    ap.add_argument("--music", action="store_true", help="only music")
    ap.add_argument("--only", default="", help="comma separated names (an sfx key, a file name or a music set)")
    ap.add_argument("--list", action="store_true", help="list asset names")
    ap.add_argument("--no-check", action="store_true", help="skip running check_audio.py afterwards")
    ap.add_argument("--fix-imports", action="store_true", help="only set loop flags in the Godot .import files")
    args = ap.parse_args(argv)
    if args.fix_imports:
        fix_imports()
        return 0

    sfx_all = sfx_defs.sfx_files()
    mus_all = music_defs.music_files()
    if args.list:
        for f, k, v in sfx_all:
            print(f"sfx   {f:24s} {sfx_defs.SFX[k]['cat']}")
        for m in mus_all:
            print(f"music {m}")
        return 0
    only = [s.strip() for s in args.only.split(",") if s.strip()]
    sel_sfx = [t for t in sfx_all if not only or t[0] in only or t[1] in only]
    sel_mus = [m for m in mus_all if not only or m in only or m.split("_")[0] in only]
    if only and not sel_sfx and not sel_mus:
        sys.exit(f"nothing matches {only} (see --list)")
    if args.music and not args.sfx:
        sel_sfx = []
    if args.sfx and not args.music:
        sel_mus = []

    t0 = time.time()
    SFX_DIR.mkdir(parents=True, exist_ok=True)
    MUSIC_DIR.mkdir(parents=True, exist_ok=True)
    keys = list(dict.fromkeys(k for _, k, _ in sel_sfx))
    for key in keys:
        fnames = [f for f, k, _ in sfx_all if k == key]  # a group is always rendered whole
        for fname, d in zip(fnames, build_sfx(key, fnames)):
            print(f"  sfx   {fname:24s} {d:6.3f}s")
    if sel_mus:
        build_music(set(sel_mus))
    if not only and not args.sfx and not args.music:
        clean_stale()
    fix_imports()
    print(f"generated in {time.time() - t0:.1f}s")
    if args.no_check:
        return 0
    import check_audio
    return check_audio.main([])


if __name__ == "__main__":
    sys.exit(main())
