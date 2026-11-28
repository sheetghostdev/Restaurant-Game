# Audio

Every sound effect and all music in Mise en Chaos is synthesized by code in
`tools/audio/`. There are no recordings, samples or third-party sounds. The
files are owned by the project (CC0). **Real recordings or composed music can
replace any file at any time under the same name**: the game only knows the
names (and, for groups, the `_1.._N` numbering).

Nobody has listened to these files. They were checked by measurement only
(see "Verification"). Treat the first listening session as a review pass.

## Regenerating

Requirements: Python 3.9+, `numpy`, `scipy`, and `ffmpeg` built with
`libvorbis`.

```bash
python3 -m pip install --user numpy scipy
python3 tools/audio/generate_audio.py            # everything + the checker (about 4 minutes)
python3 tools/audio/generate_audio.py --sfx      # only effects (about 10 s)
python3 tools/audio/generate_audio.py --music    # only music
python3 tools/audio/generate_audio.py --only chop,street,sting_failure
python3 tools/audio/generate_audio.py --list     # every file and its loudness category
python3 tools/audio/check_audio.py               # measure everything, write tools/audio/check_report.txt
tools/dev/gd.sh import                           # let Godot import new files
python3 tools/audio/generate_audio.py --fix-imports  # then set loop flags in the new .import files
```

Commit the audio files, their `.import` files and `tools/audio/check_report.txt`.
Output is deterministic: every file has a fixed seed (from its name).

| File | What it holds |
|---|---|
| `tools/audio/synth.py` | DSP toolkit: oscillators, filtered noise, modal resonators, envelopes, the tempo grid (`Song`), the stereo mix bus with circular reverb (`Mix`), WAV/OGG writers. |
| `tools/audio/sfx_defs.py` | One function per effect, and the `SFX` table (name, loudness category, number of variants). |
| `tools/audio/music_defs.py` | Instruments, harmony helpers (chord symbols to voice-led voicings), the three place sets, themes and stings. |
| `tools/audio/loudness.py` | BS.1770 loudness (K-weighting, gating), momentary max, true peak, spectral balance. |
| `tools/audio/generate_audio.py` | The pipeline: render, normalize, limit, write, clean stale files, fix `.import` loop flags, run the checker. |
| `tools/audio/check_audio.py` | The checker (below). |

## Adding a sound

1. Write `def sfx_name(rng): ...` in `tools/audio/sfx_defs.py` returning a
   mono float array (any level; the pipeline normalizes it). Use the `rng`
   for every random choice. Layer a transient, a body and a texture; call
   `body(x, rng)` for short early reflections when it happens in the room.
   Name it `*_loop` and build it circularly (`add_at(..., wrap=True)`,
   `cfilt`, whole periods) if it must loop.
2. Add it to `SFX` with a category (sets its loudness) and, for something
   the player hears constantly, `variants=3` or `4`.
3. `python3 tools/audio/generate_audio.py --only name`, then
   `tools/dev/gd.sh import` and `--fix-imports` if it is new.
4. Play it with `Audio.play_at(&"name", pos)` (positional) or
   `Audio.play_ui(&"name")`, or `Audio.loop(node, &"name_loop", on)`.
   `tests/audio_test` fails if code asks for an id without a file.

## The audio manager (`scripts/systems/audio_manager.gd`, autoload `Audio`)

- `play_at(id, pos, volume_db, pitch, local)`, `play_ui(id, volume_db)`,
  `loop(owner, id, on, volume_db)`: as before. A loop file played with
  `play_at` plays once.
- **Variants.** If `id_1`, `id_2` ... exist, `id` is a group: each play
  picks one at random, never the same one twice running, with up to ±4.5 %
  pitch. Asking for `chop_2` also plays from the `chop` group.
- **Unknown ids** warn once (`push_warning`) and are listed in
  `Audio.unknown_ids`; nothing crashes.
- **Same-sound limiter.** At most 3 copies of one sound (footsteps and
  coins 4, hover ticks 2, the alarm 1); the oldest copy is cut when a new
  one starts. The same sound started again within 25 ms is dropped.
- **Ducking.** `breakdown`, `burn_warning`, `jam`, `timer_ring`,
  `level_up`, `milestone`, `open_sign`, `day_end`, `glass_break`,
  `truck_horn` and `shutter_close` pull the music down 3-8 dB for a moment;
  a running `alarm_loop` holds it 8 dB down; stings hold it 10 dB down.
  `Audio.duck(db, seconds)` does it by hand.
- **Music.** `set_music_place(theme)` picks the set (`"street"`,
  `"train"`, `"space"`; called from `GameWorld._start_theme`, marked
  `# hook: S1`) and crossfades if stems are playing. `set_music_state`
  keeps its states: `prep` = base, `service` = base + groove, `rush` =
  all three, `menu` = title. `closing` plays the closing sting, then the
  evening theme; during the Results phase it becomes the results theme and
  in the Evening phase the evening theme (the manager listens to
  `Events.phase_changed`). `play_sting(name)` plays `closing`,
  `milestone`, `failure` or `legendary`.
- **Place bed.** On the train a quiet `train_rumble_loop`, in orbit
  `station_hum_loop`, play under everything while in the world.
- **Buses.** Master, Music, SFX, UI. The settings `master_volume`,
  `music_volume` and `sfx_volume` (SFX and UI) set them, as before.

## Mix targets

Loudness is measured, not guessed. One-shots: maximum momentary (400 ms)
loudness. Loops and music: integrated loudness over the loop. Every file
is true-peak limited to -1.5 dBTP (the checker demands below -1.0), has no
DC offset and starts and ends at silence (one-shots).

| Category | Target (LUFS) | Files |
|---|---|---|
| soft | -24 | footsteps (the player also plays them at -14 dB) |
| ui_soft | -27 | hover and focus ticks |
| ui | -21 | clicks, confirm, back, error, paper, rebinding |
| handling | -19 | pick up, put down, chop, coins, impacts, dash, toss |
| machine | -20 | arms, hoppers, splitters, sorters, hatches |
| voice | -17 | customer reactions |
| event | -16 | dings, bells, register, ping, rent and loan |
| alert | -15 | burning, breakdown, jam, kitchen timer |
| sting | -15 | open sign, day end, level up, milestone |
| loop | -20 | cooking and machine loops |
| loop_alert | -16 | fire alarm |
| ambience | -24 | crowd, rain, train rumble, station hum |
| music | -17 | full stem mix (base alone -21, base + groove -18.5); title -17, results -18, evening -19 |

A very short, sharp one-shot cannot reach its target without crushing its
attack. Those get at most 6 dB of limiting and may stay up to 5 LU under
target; the checker lists them as "peak-bound" (chops, pickups, putdowns,
catch, splitter, sorter, ui_click). Variants of one sound are levelled
together to within 1 LU so a random pick never jumps out.

Effects are 16-bit mono 44.1 kHz WAV; music is Ogg Vorbis (q4 loops, q5
stings), 44.1 kHz stereo. The whole `audio/` folder is about 20 MB.

## Sound table

"In code" says whether the game plays it today; "not yet" ones are ready
and are listed under requests in the S1 hand-back.

| File(s) | Category | Length (s) | In code | Use |
|---|---|---|---|---|
| `footstep_1..4` | soft | 0.2 | yes | Footsteps: heel, scuff, toe on tile |
| `pickup_1..4` | handling | 0.2 | yes | Hand grabs an item: rustle, light knock, lift |
| `putdown_1..4` | handling | 0.3 | yes | Item set on a counter (wood / ceramic / tin), with a settle |
| `chop_1..4` | handling | 0.3 | yes | Knife through a vegetable onto the board |
| `coin_1..4` | handling | 0.6 | not yet | Coins meeting, small sparkle (for the floating coins) |
| `dish_clink_1..3` | handling | 0.5 | yes | One plate |
| `dish_stack` | handling | 0.8 | yes | Stacking plates |
| `drop_heavy` | handling | 0.6 | yes | Crate or box landing |
| `crate_take` | handling | 0.2 | yes | Taking produce from a crate |
| `trash` | handling | 0.5 | yes | Into the bin |
| `catch` | handling | 0.2 | not yet | Catching a tossed item |
| `dash` | handling | 0.3 | not yet | Dash burst |
| `toss` | handling | 0.4 | not yet | Throwing an item to a teammate |
| `whoosh` | handling | 0.4 | yes | Generic swish (dash and toss use it today) |
| `splash` | handling | 0.9 | yes | Liquid spill |
| `glass_break` | handling | 0.7 | yes | Broken glass or plate |
| `spoil` | handling | 0.4 | yes | Food spoiled |
| `serve` | handling | 0.9 | yes | Plate served, with sparkle |
| `fridge_open` / `fridge_close` | handling | 1.1 / 0.5 | yes | Fridge door |
| `ding` | event | 1.3 | yes | Cooking done |
| `coffee_done` | event | 0.9 | yes | Espresso finished |
| `dishwasher_done` | event | 0.7 | yes | Dishwasher beeps |
| `door_bell` | event | 1.2 | yes | Guest enters |
| `cash_register` | event | 1.2 | yes | Payment |
| `order_ready` | event | 0.4 | yes | Guest ready to order |
| `customer_happy` | voice | 0.4 | not yet | Pleased guest leaving |
| `customer_angry` | voice | 0.6 | yes | Grumble |
| `truck_beep` / `truck_horn` | event | 0.4 / 0.9 | yes | Delivery truck (the train uses the horn too) |
| `ping` | event | 0.8 | yes | Player ping |
| `timer_ring` | alert | 1.0 | yes | Kitchen timer, day warnings |
| `burn_warning` | alert | 1.1 | yes | Food about to burn |
| `breakdown` | alert | 1.3 | yes | Machine breaks |
| `jam` | alert | 1.0 | not yet | A belt or machine jams (motor strains, clunk) |
| `repair_done` | event | 1.1 | yes | Fixed |
| `unjam` | machine | 0.9 | not yet | Jam cleared (ratchet, release, spin-up) |
| `build_place` / `build_lift` / `construct` | handling | 0.5 / 0.5 / 1.1 | yes | Build mode |
| `grabber` | machine | 0.4 | yes | Arm grips and drops |
| `arm_move` | machine | 0.5 | not yet | Arm swinging (servo whine, end-stop knock) |
| `hopper_drop` | machine | 0.7 | not yet | Items tumbling into a hopper |
| `splitter_flip` | machine | 0.1 | not yet | Splitter flap changes side |
| `sorter_route` | machine | 0.2 | not yet | Sorter gate pushes an item aside |
| `hatch_open` / `hatch_close` | machine | 0.7 / 0.5 | not yet | Item hatch |
| `ui_click` / `ui_hover` | ui / ui_soft | 0.07 / 0.05 | yes | Buttons |
| `ui_move` | ui_soft | 0.06 | not yet | Keyboard / gamepad focus moving |
| `ui_tab` | ui | 0.13 | not yet | Switching tabs |
| `ui_confirm` / `ui_back` | ui | 0.35 / 0.3 | yes | Menus |
| `error` | ui | 0.35 | yes | Not allowed |
| `money_spend` | ui | 0.5 | yes | Spending money |
| `rebind_listen` / `rebind_done` | ui | 0.45 / 0.37 | not yet | Waiting for a key / binding saved |
| `paper_open` / `paper_page` | ui | 0.6 / 0.3 | not yet | The Morning Paper unfolds / page turn |
| `open_sign` | sting | 1.4 | yes | Doors open |
| `day_end` | sting | 1.7 | yes | Closing chime |
| `level_up` | sting | 1.2 | yes | Reputation up (also milestones today) |
| `milestone` | sting | 2.0 | not yet | Milestone reached (chime cascade) |
| `rent_paid` | event | 0.8 | not yet | Rent paid (stamp, coins away) |
| `loan_taken` / `loan_repaid` | event | 1.2 / 1.1 | not yet | Loan signed / cleared |
| `shutter_close` | event | 1.6 | not yet | The restaurant closes for good |
| `sizzle_loop` | loop | 2.5 | yes | Grill |
| `fryer_loop` | loop | 2.5 | yes | Fryer |
| `oven_loop` | loop | 3.0 | not yet | Oven (ovens use `fire_loop` today) |
| `coffee_brew_loop` | loop | 2.4 | yes | Espresso running |
| `wash_loop` | loop | 2.4 | yes | Sink |
| `dishwasher_loop` | loop | 3.0 | yes | Dishwasher |
| `conveyor_loop` | loop | 2.0 | yes | Belts, food printer |
| `fire_loop` | loop | 3.0 | yes | Kitchen fire |
| `extinguisher_loop` | loop | 2.0 | yes | Extinguisher |
| `repair_loop` | loop | 2.0 | yes | Repairing |
| `mop_loop` | loop | 2.4 | yes | Mopping |
| `truck_engine_loop` | loop | 2.0 | yes | Truck idling |
| `alarm_loop` | loop_alert | 1.5 | yes | Fire alarm |
| `crowd_loop` | ambience | 4.0 | yes (`ambience.gd`) | Dining-room murmur |
| `rain_loop` | ambience | 4.0 | not yet | Rain on the window (the paper's rainy day) |
| `train_rumble_loop` | ambience | 3.2 | yes (manager) | Inside the dining car |
| `station_hum_loop` | ambience | 6.0 | yes (manager) | Inside the orbital station |

## Music

All loops are rendered circularly: note tails, delays and reverb that run
past the end wrap to the start, so they loop without a click and without a
crossfade. Stems of a set are rendered on one grid and have exactly the
same sample length; the game starts them on the same frame and only fades
volumes, so they stay locked.

Each set is 32 bars in four 8-bar sections (A, A', bridge, A''), with drum
fills into every section, different bass and comping in the bridge, a
varied last A (on Main Street the motif returns an octave up), and seeded humanised timing (5-7 ms) and
velocity, so a 64-80 s loop changes as it goes and does not grate over a
7-minute service.

| Set | Files | Key, tempo, feel | Base | Groove adds | Rush adds |
|---|---|---|---|---|---|
| Main Street | `street_base/groove/rush.ogg`, 64 s | Bb major, 120 BPM, swung 8ths (64 %) | Upright piano comping, two-beat bass (beats 1 and 3), brush swirl, vibes hint of the motif | Walking passing tones on 2 and 4 (with the base it becomes a walking line), guitar chunks, ride, feathered kick, brushes with ghost notes and fills | Cup-muted trumpet lead, sax-section pushes, crash, tom fills, 8th hats |
| Dining Car Express | `train_base/groove/rush.ogg`, 68.6 s | A minor, 112 BPM, 16th shuffle (57 %) | Fingerpicked steel guitar (thumb on 1 and 3), pump-organ bed, soft brush chug: the train always moves | Boom-chick bass with walk-ups, the full 16th brush chug with backbeat, kick, rail "clickety-clack" rim clicks, snare | Harmonica lead, banjo rolls, two-tone train whistle at three section starts, tambourine, crash |
| Orbital Galley | `space_base/groove/rush.ogg`, 80 s | D lydian, 96 BPM, straight | Wide detuned-saw pad, slow FM-bell arpeggio with ping-pong echo, sub bass, 4.5 s hall | Soft synth kick, clap, 16th ticks, pulsing synth bass, filtered 16th arpeggio | Gliding sine lead with echo, high bell sparkles, noise risers into sections, open hats |

**Motifs.**
- Main Street: a skipping climb F-G-Bb-D that falls back (C-Bb), answered
  by D-B-G over G7. Progression A: Bb6 G7b9 Cm7 F7 Bb6-Bb7 Eb6-Edim7
  Bb6/F-G7 Cm7-F7; the bridge goes D7 G7 C7 F7, two bars each.
- Dining Car Express: a repeated-note "whistle" pickup (E-E) leaping a
  fourth to A, then falling G-E-D; each phrase steps down Am-G-F-E7 like a
  train rolling downhill; the bridge lifts to Fmaj7 G Em7 Am Dm7 G Cmaj7 E7.
- Orbital Galley: a slow fall A-F#-E-D answered by B-G#-F#-E, where the
  G# (the lydian 4th) gives the floating sound. Chords: Dmaj9 (2 bars)
  E/D (2) Bm9 (2) Gmaj9#11 A11; the bridge drifts through Gmaj7 A/G F#m7
  Bm7 Em9 A13sus to a surprise Fmaj7.

**Themes and stings.**

| File | Length | Character |
|---|---|---|
| `title.ogg` | 46 s loop | The Main Street tune by the full band at 124 BPM: A, bridge, A with glockenspiel doubling |
| `evening.ogg` | 51 s loop | Evening planning: 76 BPM, Eb major, the motif slowed down on vibes over a lo-fi tine piano, soft bass, squashed brushes, vinyl crackle, tape wobble |
| `results.ogg` | 38 s loop | Results: 100 BPM, F major, tine piano, guitar plucks, vibes tune, shaker |
| `sting_closing.ogg` | 7.3 s | "That's a wrap": the motif falling over IV - iv - I, slowing |
| `sting_milestone.ogg` | 5.0 s | Brass fanfare on the motif, timpani roll, Bb major 9 with cymbal swell and bells |
| `sting_failure.ogg` | 8.3 s | A slow, sorry descent to a low minor chord; not a joke |
| `sting_legendary.ogg` | 10.8 s | The motif in triumph: brass, wordless choir, pad, bells, a lift to C major |

## Verification

`tools/audio/check_audio.py` measures every file and writes
`tools/audio/check_report.txt`. It checks: decodes and format; duration
range; true peak below -1 dBTP, no clipping, DC offset below 0.002;
loudness within 1.5 LU of the category target (or "peak-bound", see
above); not silent; spectrum neither all sub-bass (< 75 % below 60 Hz) nor
all hiss (< 75 % above 4 kHz), centroid 100-8000 Hz; one-shots start and
end at silence; loops have no seam step or slope change bigger than the
file's own 99.9th percentile (WAV) and no broadband click energy at the seam
above the file's 99.5th percentile window (WAV and Vorbis); a set's stems
have identical length equal to 32 bars at its tempo, build up in loudness
and do not clip together; every sound id in the game's code has a file; the
folder is under 25 MB.

`tests/audio_test` (headless Godot) checks the manager: every id used in
code resolves to a stream, variants are picked at random without repeats,
unknown ids warn once, the music set follows the place, the stem mix
follows the phase, volume settings reach the buses, the limiter holds and
alerts duck the music.

What cannot be checked without ears: whether anything sounds good, whether
the motifs are memorable, whether the mix between effects and music feels
right in play, whether a loop gets tiring, and whether the synthesized
voices read as people. Those need a listening pass.
