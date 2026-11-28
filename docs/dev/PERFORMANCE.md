# Performance

How fast the game runs, how it is measured, the budget it is held to, and
the rules that keep it fair on a slow machine. Package Q1 built the tools
and made the fixes listed here.

**Read this first.** Every number below comes from a shared cloud machine:
4 cores used by several people at once (load average 5 to 8 during these
runs) and no graphics card (pictures are drawn by the software renderer,
lavapipe). Absolute milliseconds are rough and run high; compare before and
after on the same scenario, run several times, and look at the spread. What
this machine cannot tell you at all is listed at the end.

## The tools

| What | How |
|---|---|
| Frame cost per scenario | `tools/dev/perf/perf.sh run <scenario> [runs] [--probe] [--attribute]` |
| All headless scenarios | `tools/dev/perf/perf.sh all [runs]` |
| Rendered: draw calls, primitives, what each part costs | `tools/dev/perf/perf.sh render <scenario> <low/medium/high/ultra> [--breakdown]` |
| Online, host and client | `tools/dev/perf/perf.sh net [runs] [--net-lag=MS] [--net-loss=P] [--slow-client=MS --walk]` |
| Spikes: first builds, panels, end of day, saves | `tools/dev/gd.sh run res://tools/dev/perf/perf_runner.tscn -- --scenario=hitches [--prewarm]` |
| Long sessions | `tools/dev/perf/perf.sh days [N]` (and `--scenario=churn`) |
| The loading card and first-appearance hitches, rendered | `tools/dev/perf/perf.sh loading [--no-loading] [--quality=P]` |
| One clock: game time at forced frame rates | `tools/dev/gd.sh run res://tools/dev/perf/clock_probe.tscn` |
| Regression test (counts, clock, idle traffic) | `tools/dev/gd.sh test perf_test` |

**Scenarios** (fixed seeds; the players are driven by a seeded bot that
walks to somewhere in the building along a path, stops to "work" for a
moment, sometimes keeps leaning on the counter, dashes now and then):

- `street`: Main Street day 1, one player, the first guests.
- `rush`: Main Street grown as far as it goes, the clock held in the last
  rush hour, six players, the dining room kept full, four helpers (waiter,
  busser, dish hand, stocker) and the self-running burger line from
  `tests/autodiner_layout.gd`. About 2,000 nodes, 25-30 guests, 67 fixtures.
- `train`: the same on the Dining Car Express (coffee-shop line), moving,
  in a tunnel.
- `station`: the same on the Orbital Galley (bar line) during a gravity
  hiccup.
- `net`: a 4-player online session on Main Street (2 players on the host,
  2 on a joining process); both processes report.

**What a run reports**: busy time per frame (from the first physics step of
the frame to the end of the last `_process`, i.e. scripts, physics and the
engine's own per-frame work, without rendering) as mean, 95th and 99th
percentile and worst; that split into physics and process; physics steps
per frame; node, object, orphan and resource counts; memory; the process's
own CPU time per frame (`/proc/self/stat`: this barely moves when other
programs share the machine, so it is the best guess here at "a quiet
machine"); bytes per second online; draw calls and primitives when
rendered. `--probe` adds the game's own named timers (PerfProbe) and
counters (path searches); `--attribute` times every node's `_process` and
`_physics_process` by script (it costs a little itself: read the shares,
not the totals).

**PerfProbe** (`scripts/core/perf_probe.gd`) is the sampling switch. Off
(always, in a real game) a probe is one static call and a bool test and
stores nothing (`perf_test` checks this). Probes in use: `tick:<kind>`
(GameWorld's server tick by kind of entity), `player.*` (movement parts),
`nav.find_path`, `nav.rebuild` and the counters `nav.paths`,
`nav.rebuilds`.

## The budget

**Scenario `rush`: game scripts + physics at most 6 ms per frame on
average and 10 ms at the 99th percentile, on a quiet modest 4-core CPU.**

Why: a 60 fps frame is 16.7 ms. Godot draws on the main thread too: with
the 400-550 draw calls this game issues, submitting a frame costs a
handheld-class CPU roughly 4-7 ms, and the engine's own per-frame work
(transforms, skeletons, audio mixing, input) another 1-2 ms. Six
milliseconds of game logic leaves room for both with a margin for the busy
moments; ten at the 99th percentile keeps the worst frames inside 16.7 ms
(no visible stutter at 60 fps) as long as rendering stays near its average.
Measured as "process CPU time per frame" on this machine (the closest
thing to quiet here), and as busy time with the spread when it is loaded.

**Whether `rush` meets it: not established (not done).** Under load here
it does not (busy 8.6-10.6 ms mean, 18-42 ms p99 after the fixes); the
quiet-machine estimate (process CPU time per frame) was added but not yet
measured for every scenario.

Interleaved before/after runs (base = commit 0b122b5 with the harness
copied in, new = this branch; same load; 15 s windows; busy ms):

| Scenario | Before mean (runs) | After mean (runs) | Before p99 | After p99 |
|---|---|---|---|---|
| rush | 9.38 / 13.70 / 12.27 | 8.60 / 10.37 / 10.56 | 19.1 / 43.3 / 36.0 | 18.5 / 31.9 / 42.4 |
| train | 10.81 / 10.57 / 10.24 | 7.64 / 12.01 (2 runs) | 37.3 / 29.2 / 30.6 | 19.7 / 37.1 |
| station, street, net | not done (A/B stopped at wrap-up) | | | |

Spread between runs is as large as the gains: read these as "a little
better", not as exact savings. Baseline alone (3 runs each, before any fix):
street 2.54 ms mean (2.26-2.79), p99 7.7; rush 9.36 (8.35-9.87), p99 30.5;
train 10.57 (9.97-11.27), p99 29.1; station 9.78 (9.36-10.54), p99 28.0;
online host 4.95 / client 4.56 ms mean (1 run).

## What was fixed

Per-script costs come from `--attribute` on single runs (ms per frame).

| Fix | Where | Before | After |
|---|---|---|---|
| Rigs: no arrays or dictionaries per update, look read once, unchanged bones/eyes/brows not rewritten | `art/character_rig.gd` | rush 1.22, train 2.27 (49 people) | rush ~1.0, train 1.15 (42) |
| Rigs: props and face toggles skipped when their inputs did not change | same | (included above) | |
| Corner assist: a blocked sideways sweep is not retried longer | `player/player_character.gd` | 0.43 | 0.10 |
| Separation: the actors group once per physics step | same | PlayerCharacter 1.56 total | 1.24 total |
| `GameWorld.players()` kept between calls; `Models.instance` asks the disk once per key | `core/game_world.gd`, `art/models.gd` | small, not separately measured | |

Not fixed (biggest remaining in `rush`): InteractionSystem targeting 1.3 ms
(proposal below), MachineRegistry 1.2 ms (A4's parts, not broken down: not
done), PlayerCharacter `move_and_slide` 0.74 ms (engine), GameWorld's
server tick 0.55 ms, SeatingTable 0.38 ms (proposal), HUD 0.3 ms (V3).

## Hitches

Headless, `--scenario=hitches` (worst frame in ms; call = the call itself):

| Moment | Before |
|---|---|
| First build of a model | 5-25 ms each, 201 models 1.0 s in all (apple pie 25, calzone 22, rapid sink 21) |
| A new group of guests | call 50, frame 56 |
| Catalog opens (V3) | call 114-156, frame 175-208, every time |
| Recipe book opens (V3) | call 13.5, frame 35 |
| Late joiner snapshot (host) | 2.8 ms, 38 KB |
| Service ends | frame 32 |
| The day's results (autosave) | call 163-334, worst frame up to 965: career end of day 40, results screen (V3) 97, autosave 14 |
| The evening (autosave) | call 30, frame 42 |
| Day rollover | call 66, frame 111 |
| A save at a safe point | make_save 4, to text 1, write+verify 5 ms (24 KB): does not stall |

Fixed: models, recipes, people and one draw of every material, shader and
effect are now built behind the loading card (`scripts/core/loading_screen.gd`,
`prewarm.gd`; used by `main.gd` from the menu, between tour legs and when a
joiner's restaurant arrives). Rendered (lavapipe), the load that used to
freeze the window for 1.5 s with no frame now shows the card and a moving
bar; the 13 s first-draw frame of lavapipe still happens, behind the card.
**"After" numbers for the list above: not done** (`--scenario=hitches
--prewarm` exists, not yet run). Lavapipe hitch measurements were too noisy
(1-2.4 s usual frames) to show the shader warm-up.

## One clock

The rule (`scripts/core/game_clock.gd`): every gameplay timer, the day, a
guest's patience, cooking, machines, spoiling and melting, hazards, holds,
and the players' movement advance in `_physics_process` (or the world's
`server_tick`, which runs there) by the physics step. Nothing that decides
the game may tick on the render frame.

What was there already: the brief for this package said guests' patience
and cookers ticked in `_process`. In this code they don't: patience runs in
`CustomerManager._physics_process`, cooking in `Cooker.server_tick`. What
the engine does when a frame is slow was measured (`clock_probe`):

| Forced frame rate | physics, process, timer, day (game s per 6 real s) | cook / wait / day per physics second |
|---|---|---|
| 60 | 6.07 / 6.05 / 6.05 / 6.07 | 0.945 / 0.60 / 1.0 |
| 30 | 6.03 / 6.00 / 6.00 / 6.03 | same |
| 15 | 6.08 / 6.05 / 6.05 / 6.08 | same |
| 8 | 6.12 / 6.01 / 6.01 / 6.12 | same |
| 4 | 3.37 / 3.33 / 3.33 / 3.37 (slow motion, all together) | same |
| one 2 s stall | 0.13 s lost to it (8 steps) | |

(cook 0.945: the patty went on just before the window; wait 0.6: a queued
guest's patience runs at 0.6. Both are the same at every rate: no drift.)

Godot runs at most 8 physics steps per rendered frame and, when a frame is
longer than that, drops the rest of the time for physics and for
`_process` alike. So down to 7.5 frames a second the game runs in real time
and every clock agrees; below that the whole game slows down together
(guests, food and players alike: slow motion, nobody cheated); and a long
hitch (alt-tab, a disk stall) costs at most 8 steps, 0.13 s of game time: it
cannot burn food or cost a guest. That is the clamp; it needs nothing more.

What was changed (the only behaviour changes in this package, all towards
fairness):

1. **Holds** on expansion plots and wall handles built up on the physics
   step and wound back on the render frame; both now use the physics step.
2. **Taps shorter than a frame.** Buttons are read as "is it down now?" once
   per physics step. At 8 fps a frame is 125 ms, longer than a quick tap:
   the key went down and up between two reads and the press was lost. Every
   press seen as an input event now counts as down for the next physics step
   (and the next frame's `_process` readers). Presses lasting a frame or more
   behave exactly as before. (`scripts/player/input_manager.gd`; checked by
   `perf_test`.)
3. **An online client below 7.5 fps.** The host is the authority for every
   timer, but a client moves its own player on its own physics clock. Below
   the step cap that clock slows while the host's guests and food run at
   full speed: measured, a client at 5 fps walked at 0.61 of the speed it
   has at full frame rate. Its own player's movement now counts each step
   for the real time the frame took, at most 0.25 s per frame
   (`GameClock.catchup()`, used only by `PlayerCharacter` for a local player
   on a client): 0.92, against 0.90 at full frame rate (the bot turns every
   half second, so neither reaches walking speed). Host and offline play are
   unchanged. The host's movement check refills at real-time speed, so this
   never trips it.

Online, clients extrapolate nothing that decides the game: other people's
positions are played back from a short buffer on the real clock
(`NetSnapshots`, at most 0.12 s of extrapolation), and timers shown on a
client (patience dials, cooking) come from the host's state.

Machine parts (package A4) were checked for the same problem: none decides
anything on the render frame. `sink.gd` (lines 104-118) runs the washing
animation timer in `_process` on clients only, and `linked_port.gd`
(lines 206-223) times when an item in the tube is hidden there: both are
looks, not rules.

## Quality presets

Software renderer, service with two players, 960x540 (draw calls / primitives):

| Place, Low | Before | After (items and town cast no shadow) |
|---|---|---|
| Main Street | 266 / 485k | 248 / 429k |
| Train | 330 / 528k | 315 / 493k |
| Station | 271 / 389k | 245 / 347k |

Low also now gives guests and staff their far-away body (players keep the
full one); measured breakdown of the grown rush before that change: people
152k primitives at both Low and High, fixtures 195k/249k, building 183k,
surroundings 80k/149k. **Not done:** after-numbers for that change, Medium /
High / Ultra in three places, `render_check.sh` per preset (not run), and a
frame-rate cap / v-sync row (both already exist as settings `max_fps` and
`vsync`).

## Long sessions

Ten days with the soak bots (`perf.sh days 10`): orphan nodes 0 every day;
nodes 1,340-1,440 (flat from day 3); objects 5,150 -> 5,480 (+35 a day);
entities 62 -> 70; the save 16 -> 18 KB. **Memory grows about 4 MB a day**
(192 -> 231 MB, day 2 -> 11). Cause not found (not done): days without
guests are flat (+0.3 MB/day); guests and dishes coming and going alone level
off once the character mesh cache (96 bodies, about 25 MB) is full; live
customer groups are freed. Tour legs freeing the previous restaurant: not
measured (not done).

## The regression test

`tests/perf_test` (about a minute) checks, with no wall-clock assertion:
the heavy scenario stays under 3,500 nodes and 11,000 objects with no
orphan nodes, searches paths fewer than 30 times per game second and does
not rebuild the walking grid; an idle hosted restaurant broadcasts under
1.5 KB per game second; forced 6 fps frames and a 1.2 s stall give the day,
a patty on the grill and a waiting guest exactly the players' game time and
cost no more than the step cap; a sub-frame tap reaches the next physics
step; PerfProbe stores nothing when off. Measured today: 2,240 nodes, 6,250
objects, 2.2 path searches per game second, 665 bytes per game second idle
(the morning truck driving in, its sounds, the inventory once a second).
Per-frame allocations are not checked: Godot gives scripts no allocation
counter, and memory deltas per frame are too noisy to assert on.

## Requests for other owners

- **Interaction (owner of `scripts/interaction`)**:
  `tools/dev/perf/proposed/interaction_targeting.patch`. Targeting is 1.3 ms
  a frame with six players (score 0.83, candidates 0.23): ask USE only when
  GRAB says nothing (the same score), and list loose items and
  interactables once per step for all players. Not applied or tested.
- **A4**: `tools/dev/perf/proposed/seating_table_chairs.patch`: every table
  formats a string key and works out its seated sides every frame (0.3-0.55
  ms); skip unless the machines' epoch or the table's cell/lifted changed.
  Not applied or tested; check `seated_sides()` reads only the grid.
  MachineRegistry (1.2 ms in `rush`) not broken down: not done.
- **V3**: the catalog is rebuilt on every opening (114-156 ms); the results
  screen build is 97 ms of the end-of-day spike; the HUD costs 0.3-0.5 ms a
  frame. Build once and update on change.
- `EventManager._update_alarm` (`scripts/systems`) scans every fixture's
  components each physics step; cache the Flammable list per machines
  epoch (not done).

## What could not be measured here

- **Real GPU frame rate and GPU time.** Everything rendered here goes
  through a software rasterizer at 1-3 seconds a frame. Draw calls and
  primitives are real; how long the GPU takes for them, and the cost of the
  post effects per preset, are not.
- **Shader compilation stutter.** On a real card Godot compiles pipelines
  in the background with fallback shaders; lavapipe compiles them on the
  CPU in the frame (one world's first frame took 13 s). The loading card
  draws everything once behind it, but whether any first-draw stutter is
  left in play can only be judged on real hardware.
- **Steam Deck** (or any handheld): CPU clocks, thermal limits, the GPU.
- **A quiet machine.** The closest thing here is the process's own CPU time
  per frame.

**What the owner should measure first on real hardware:** (1) the `rush`
scenario's frame time on the Deck at Low and Medium
(`perf.sh run rush` and rendered with a real GPU: `perf.sh render rush low
--breakdown` without xvfb), against the budget above; (2) GPU time per
preset in the three places (Godot's profiler, or MangoHud), especially
SSAO, glow and the depth-of-field blur on Medium and High; (3) a cold start
from the menu with the loading card, watching for stutter in the first
minute of service (a new dish, the first fire); (4) a 4-player online
session with one client on the Deck.
