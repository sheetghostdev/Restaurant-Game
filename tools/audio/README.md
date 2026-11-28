# Synthesized audio

Every sound effect in `audio/sfx/` and all music in `audio/music/` is made
by the code in this folder: oscillators, filtered noise, modal resonators,
Karplus-Strong strings, FM, formant voices, envelopes and a circular
convolution reverb. No samples or recordings. The files are owned by the
project (CC0) and can be replaced by real recordings under the same names.

```bash
python3 -m pip install --user numpy scipy      # plus ffmpeg with libvorbis
python3 tools/audio/generate_audio.py           # everything, then check_audio.py
python3 tools/audio/check_audio.py              # measurements -> check_report.txt
```

| File | Role |
|---|---|
| `synth.py` | DSP toolkit, tempo grid, mix bus, writers |
| `sfx_defs.py` | Effect functions and the `SFX` table |
| `music_defs.py` | Instruments, harmony, the three place sets, themes, stings |
| `loudness.py` | BS.1770 loudness, true peak, spectral balance |
| `generate_audio.py` | Render, normalize, limit, write, fix `.import` loop flags |
| `check_audio.py` | The checker; `check_report.txt` is its last report |

The full guide (how to add a sound, the sound table, the music structure,
mix targets and what the checker verifies) is `docs/dev/AUDIO.md`.
