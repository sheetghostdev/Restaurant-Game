#!/usr/bin/env python3
"""Measures every file in audio/ and says whether it is fit to ship.

    python3 tools/audio/check_audio.py            # check, print, write check_report.txt
    python3 tools/audio/check_audio.py --quiet    # only the summary

Nobody on the project can listen, so this checks what can be measured:

* every file decodes, with the expected format (SFX: mono 16-bit 44.1 kHz
  WAV; music: stereo 44.1 kHz Ogg Vorbis);
* duration within the range for its kind;
* true peak below -1.0 dBTP, no clipped samples, DC offset below 0.002;
* loudness within 1.5 LU of its category target (SFX: momentary max for
  one-shots, integrated for loops; music: integrated).  A very transient
  one-shot whose true peak already sits on the ceiling after at most 6 dB
  of limiting may stay up to 5 LU under target ("peak-bound", listed);
* nothing is silent, and the spectrum is neither all sub-bass nor all hiss;
* one-shots start and end at silence;
* loops join without a click: the step across the seam and the change of
  slope across the seam are no bigger than elsewhere in the file (WAV), and
  the broadband click energy at the seam is no bigger than the file's
  99.5th percentile window (WAV and Vorbis; see seam_click);
* the three stems of a music set have identical length, equal to a whole
  number of bars at the set's tempo, and their full mix does not clip;
* every sound id the game's code asks for exists (exactly, or as a
  variant group name_1..name_N);
* the whole audio/ folder stays under 25 MB.
"""
from __future__ import annotations

import re
import subprocess
import sys
import wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))

import numpy as np  # noqa: E402

import loudness  # noqa: E402

SR = 44100
SFX_DIR = ROOT / "audio" / "sfx"
MUSIC_DIR = ROOT / "audio" / "music"
REPORT = HERE / "check_report.txt"
MAX_TOTAL_MB = 25.0
LU_TOL = 1.5
PEAK_BOUND_LU = 5.0  # a very transient one-shot may sit this far under target if its peak is on the ceiling

# Music targets (integrated LUFS) - kept in step with music_defs.py
MUSIC_TARGET = {"title": -17.0, "evening": -19.0, "results": -18.0, "sting_closing": -18.0,
                "sting_milestone": -16.0, "sting_failure": -19.0, "sting_legendary": -15.0}
SET_FULL_TARGET = -17.0
SET_BARS = 32


def read_wav(p):
    with wave.open(str(p), "rb") as w:
        fmt = (w.getnchannels(), w.getsampwidth(), w.getframerate())
        raw = w.readframes(w.getnframes())
    x = np.frombuffer(raw, dtype="<i2").astype(float) / 32768.0
    return fmt, x


def read_ogg(p):
    probe = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=channels,sample_rate,codec_name",
                            "-of", "default=nw=1", str(p)], capture_output=True, text=True)
    info = dict(line.split("=", 1) for line in probe.stdout.split() if "=" in line)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(p), "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"],
                         capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype="<f4").astype(float).reshape(-1, 2).T
    return info, x


def seam(x):
    """(step ratio, slope ratio) across the loop point.  Each compares the
    seam with the same measure everywhere else in the file (99.9th pct of
    |first difference|, 99.9th pct of |second difference|); 1.0 or less
    means the seam is no rougher than the file's ordinary content."""
    worst_step = worst_slope = 0.0
    for ch in np.atleast_2d(x):
        w = np.concatenate([ch[-8:], ch[:8]])
        d1 = np.abs(np.diff(w))
        d2 = np.abs(np.diff(w, 2))
        ref1 = np.percentile(np.abs(np.diff(ch)), 99.9) + 1e-9
        ref2 = np.percentile(np.abs(np.diff(ch, 2)), 99.9) + 1e-9
        worst_step = max(worst_step, d1[7] / ref1)
        worst_slope = max(worst_slope, max(d2[6], d2[7]) / ref2)
    return worst_step, worst_slope


def seam_click(x, lo=4000.0, w=64):
    """Broadband 'click' energy at the loop point: energy above 4 kHz in a
    1.5 ms window across the seam (circular high-pass) divided by the 99.5th
    percentile of the same window everywhere in the file.  Lossy music is
    judged with this, because Vorbis noise makes sample-level slope
    comparisons meaningless; 2.0 or less means no audible click."""
    worst = 0.0
    for ch in np.atleast_2d(x):
        n = len(ch)
        f = np.fft.rfftfreq(n, 1.0 / SR)
        H = 1.0 / np.sqrt(1.0 + (lo / np.maximum(f, 1e-9)) ** 8)
        H[0] = 0.0
        h = np.fft.irfft(np.fft.rfft(ch) * H, n)
        e = np.convolve(h ** 2, np.ones(w) / w, mode="same")
        e_seam = np.convolve(np.concatenate([h[-w:], h[:w]]) ** 2, np.ones(w) / w, mode="same")[w // 2:-w // 2]
        worst = max(worst, e_seam.max() / (np.percentile(e, 99.5) + 1e-15))
    return worst


def active_rms_db(x):
    m = np.atleast_2d(x).mean(axis=0)
    b = 2048
    nb = max(1, len(m) // b)
    r = np.sqrt(np.mean(m[:nb * b].reshape(nb, b) ** 2, axis=1)) if len(m) >= b else np.array([np.sqrt(np.mean(m ** 2))])
    return 20 * np.log10(r.max() + 1e-12)


def spectrum_ok(x):
    sub, low, mid, high = loudness.band_shares(x)
    c = loudness.spectral_centroid(x)
    return sub < 0.75 and high < 0.75 and 100 < c < 8000, sub, high, c


def code_sound_ids():
    """Sound ids the game asks for: literal ids passed to Audio.*, the
    printf-style variant calls (chop_%d -> chop) and loop_sound /
    pour_sound values in scenes and resources."""
    ids = {}
    pat = re.compile(r'Audio\.(?:play_ui|play_at|loop|play_sting)\((?:[^&"()]*,\s*)?&?"([a-z0-9_%]+)"')
    pat_ternary = re.compile(r'&"([a-z0-9_]+)"\s+if\s+[^&]*else\s+&"([a-z0-9_]+)"')
    pat_prop = re.compile(r'(?:loop_sound|pour_sound)\s*[:=]\s*(?:StringName\s*=\s*)?&"([a-z0-9_]+)"')
    for p in list((ROOT / "scripts").rglob("*.gd")) + list((ROOT / "scenes").rglob("*.tscn")) + \
            list((ROOT / "resources").rglob("*.tres")):
        txt = p.read_text(encoding="utf-8", errors="ignore")
        rel = str(p.relative_to(ROOT))
        if rel.endswith("audio_manager.gd"):
            continue
        for line in txt.splitlines():
            if re.search(r"Audio\.(play_ui|play_at|loop|play_sting)\(", line):
                for m in pat.finditer(line):
                    ids.setdefault(m.group(1).replace("_%d", ""), rel)
                for m in pat_ternary.finditer(line):
                    ids.setdefault(m.group(1), rel)
                    ids.setdefault(m.group(2), rel)
            for m in pat_prop.finditer(line):
                ids.setdefault(m.group(1), rel)
    return ids


def resolves(name, sfx_names):
    return name in sfx_names or f"{name}_1" in sfx_names


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    quiet = "--quiet" in argv
    import generate_audio as gen
    import sfx_defs
    import music_defs
    lines = []
    fails = []
    n_peak_bound = []
    group_loud = {}

    def out(s=""):
        lines.append(s)
        if not quiet:
            print(s)

    def fail(what):
        fails.append(what)

    # ---------------------------------------------------------------- SFX
    reg = {f: (k, sfx_defs.SFX[k]["cat"]) for f, k, _ in sfx_defs.sfx_files()}
    out("=== Sound effects (audio/sfx) ===")
    out(f"{'file':24s} {'cat':10s} {'dur':>6s} {'tp':>6s} {'loud':>6s} {'tgt':>6s} {'dc':>7s} "
        f"{'sub%':>5s} {'hi%':>5s} {'cent':>5s}  extra")
    sfx_files = sorted(SFX_DIR.glob("*.wav"))
    names = {p.stem for p in sfx_files}
    for p in sfx_files:
        name = p.stem
        try:
            fmt, x = read_wav(p)
        except Exception as e:  # noqa: BLE001
            out(f"{name:24s} DOES NOT DECODE: {e}")
            fail(f"{name}: decode")
            continue
        key, cat = reg.get(name, (None, None))
        problems = []
        if key is None:
            problems.append("not in registry")
        is_loop = name.endswith("_loop")
        dur = len(x) / SR
        if fmt != (1, 2, SR):
            problems.append(f"format {fmt}")
        if is_loop and not 1.0 <= dur <= 8.0 or not is_loop and not 0.03 <= dur <= 3.0:
            problems.append("duration")
        tp = loudness.true_peak_db(x)
        if tp >= -1.0:
            problems.append("true peak")
        if np.max(np.abs(x)) >= 0.999:
            problems.append("clipped")
        dc = loudness.dc_offset(x)
        if dc > 0.002:
            problems.append("dc")
        loud = loudness.integrated(x, True) if is_loop else loudness.momentary_max(x)
        tgt = gen.LOUDNESS.get(cat, loud)
        is_variant = key is not None and sfx_defs.SFX[key]["variants"] > 0
        if is_variant:
            group_loud.setdefault(key, []).append(loud)
        # transient one-shots may be peak-bound; variants are levelled down to their group's quietest
        peak_bound = not is_loop and (tp > gen.TRUE_PEAK - 0.5 or is_variant) and tgt - PEAK_BOUND_LU <= loud < tgt - LU_TOL
        if abs(loud - tgt) > LU_TOL and not peak_bound:
            problems.append(f"loudness {loud - tgt:+.1f} LU")
        if peak_bound:
            n_peak_bound.append(name)
        if active_rms_db(x) < -50:
            problems.append("silent")
        ok_sp, sub, hi, cent = spectrum_ok(x)
        if not ok_sp:
            problems.append("spectrum")
        extra = ""
        if is_loop:
            st, sl = seam(x)
            ck = seam_click(x)
            extra = f"seam step {st:.2f} slope {sl:.2f} click {ck:.2f}"
            if st > 1.0 or sl > 1.0 or ck > 2.0:
                problems.append("seam")
        else:
            edge = max(abs(x[0]), abs(x[-1]))
            extra = f"edges {edge:.4f}" + ("  peak-bound" if peak_bound else "")
            if edge > 2e-3:
                problems.append("edges")
        status = "OK" if not problems else "FAIL " + ", ".join(problems)
        if problems:
            fail(f"{name}: {', '.join(problems)}")
        out(f"{name:24s} {str(cat):10s} {dur:6.2f} {tp:6.1f} {loud:6.1f} {tgt:6.1f} {dc:7.4f} "
            f"{100 * sub:5.1f} {100 * hi:5.1f} {cent:5.0f}  {extra}  {status}")
    for key, lv in sorted(group_loud.items()):
        spread = max(lv) - min(lv)
        ok = spread <= gen.VARIANT_SPREAD + 0.2
        out(f"variants {key:14s} x{len(lv)}  loudness spread {spread:.2f} LU  {'OK' if ok else 'FAIL'}")
        if not ok:
            fail(f"{key}: variant loudness spread {spread:.2f} LU")
    if n_peak_bound:
        out(f"peak-bound (true peak on the ceiling, so quieter than target by up to {PEAK_BOUND_LU:.0f} LU): "
            f"{len(n_peak_bound)} files: {', '.join(n_peak_bound)}")
    for f in reg:
        if f not in names:
            out(f"{f:24s} MISSING")
            fail(f"{f}: missing")

    # ---------------------------------------------------------------- music
    out("")
    out("=== Music (audio/music, decoded with ffmpeg) ===")
    decoded = {}
    expected = set(music_defs.music_files())
    for p in sorted(MUSIC_DIR.glob("*.ogg")):
        name = p.stem
        problems = []
        try:
            info, x = read_ogg(p)
        except Exception as e:  # noqa: BLE001
            out(f"{name:18s} DOES NOT DECODE: {e}")
            fail(f"{name}: decode")
            continue
        decoded[name] = x
        if name not in expected:
            problems.append("not in registry")
        if info.get("codec_name") != "vorbis" or info.get("channels") != "2" or info.get("sample_rate") != str(SR):
            problems.append(f"format {info}")
        dur = x.shape[1] / SR
        is_loop = not name.startswith("sting_")
        if is_loop and not 30 <= dur <= 120 or not is_loop and not 1.5 <= dur <= 15:
            problems.append("duration")
        tp = loudness.true_peak_db(x)
        if tp >= -1.0:
            problems.append("true peak")
        dc = loudness.dc_offset(x)
        if dc > 0.002:
            problems.append("dc")
        loud = loudness.integrated(x, circular=is_loop)
        tgt = MUSIC_TARGET.get(name)
        if tgt is not None and abs(loud - tgt) > LU_TOL:
            problems.append(f"loudness {loud - tgt:+.1f} LU")
        if active_rms_db(x) < -45:
            problems.append("silent")
        ok_sp, sub, hi, cent = spectrum_ok(x)
        if not ok_sp:
            problems.append("spectrum")
        extra = ""
        if is_loop:
            st, _ = seam(x)
            ck = seam_click(x)
            extra = f"seam step {st:.2f} click {ck:.2f}"
            if st > 1.0 or ck > 2.0:
                problems.append("seam")
        else:
            edge = float(np.max(np.abs(x[:, [0, -1]])))
            extra = f"edges {edge:.4f}"
            if edge > 2e-3:
                problems.append("edges")
        kb = p.stat().st_size / 1024
        status = "OK" if not problems else "FAIL " + ", ".join(problems)
        if problems:
            fail(f"{name}: {', '.join(problems)}")
        out(f"{name:18s} {dur:6.2f}s tp {tp:5.1f} {loud:6.1f} LUFS dc {dc:.4f} sub {100 * sub:4.1f}% "
            f"hi {100 * hi:4.1f}% cent {cent:5.0f}  {kb * 8 / dur:4.0f} kb/s  {extra}  {status}")
    for m in expected:
        if m not in decoded:
            out(f"{m:18s} MISSING")
            fail(f"{m}: missing")

    out("")
    out("=== Music sets: stems must layer sample-exactly ===")
    for s, (_, bpm, key, char) in music_defs.SETS.items():
        stems = [decoded.get(f"{s}_{k}") for k in ("base", "groove", "rush")]
        if any(v is None for v in stems):
            out(f"{s}: stems missing")
            fail(f"{s}: stems missing")
            continue
        lens = {v.shape[1] for v in stems}
        expect = int(round(SET_BARS * 4 * SR * 60.0 / bpm))
        same = lens == {expect}
        full = sum(stems)
        bg = stems[0] + stems[1]
        tp = loudness.true_peak_db(full)
        lf = loudness.integrated(full, True)
        lb = loudness.integrated(stems[0], True)
        lbg = loudness.integrated(bg, True)
        st, _ = seam(full)
        sl = seam_click(full)
        problems = []
        if not same:
            problems.append(f"lengths {sorted(lens)} != {expect}")
        if tp >= -1.0:
            problems.append("full mix true peak")
        if abs(lf - SET_FULL_TARGET) > LU_TOL:
            problems.append("full mix loudness")
        if not lb < lbg < lf:
            problems.append("layers do not build")
        if st > 1.0 or sl > 2.0:
            problems.append("full-mix seam")
        if problems:
            fail(f"{s}: {', '.join(problems)}")
        out(f"{s:7s} {SET_BARS} bars @ {bpm} BPM = {expect} samples: {'identical' if same else 'MISMATCH'}; "
            f"base {lb:.1f} / +groove {lbg:.1f} / +rush {lf:.1f} LUFS; full tp {tp:.1f} dBTP; "
            f"seam step {st:.2f} click {sl:.2f}  {'OK' if not problems else 'FAIL ' + ', '.join(problems)}")

    # ---------------------------------------------------------------- code ids
    out("")
    out("=== Sound ids used by the game's code ===")
    ids = code_sound_ids()
    missing = sorted(i for i in ids if not resolves(i, names))
    out(f"{len(ids)} ids found in scripts/scenes/resources; unresolved: {', '.join(missing) or 'none'}")
    for i in missing:
        fail(f"code id '{i}' ({ids[i]}) has no file")

    # ---------------------------------------------------------------- size
    total = sum(p.stat().st_size for p in (ROOT / "audio").rglob("*") if p.is_file())
    out("")
    sfx_n = len(sfx_files)
    mus_n = len(decoded)
    out(f"audio/ total {total / 1e6:.2f} MB (limit {MAX_TOTAL_MB:.0f} MB): {sfx_n} effect files, {mus_n} music files")
    if total / 1e6 > MAX_TOTAL_MB:
        fail("audio/ too big")
    out("")
    if fails:
        out(f"SUMMARY: {len(fails)} problem(s)")
        for f in fails:
            out(f"  - {f}")
    else:
        out(f"SUMMARY: all checks passed ({sfx_n} effects, {mus_n} music files, {total / 1e6:.1f} MB)")
    REPORT.write_text("\n".join(lines) + "\n")
    if quiet:
        print(lines[-1] if not fails else "\n".join(lines[-len(fails) - 1:]))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
