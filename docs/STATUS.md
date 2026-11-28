# Status: Mise en Chaos v0.9.0

This build is **not 1.0**. The game content and systems planned for 1.0 are
in and tested by automated suites, but release work, a final QA pass and
balance tuning are not done, and nothing here has been played by a person.

## What is in

| Area | State | Where to read |
|---|---|---|
| Saves (3 slots, safe points, backups) | Done, tested | `docs/ARCHITECTURE.md` |
| Controls (rebinding, glyphs, assists, rumble) | Done, tested | `docs/dev/SPEC_1_0.md` 5.1 |
| Online: Steam, LAN discovery, direct IP, rejoin, late join | LAN and direct tested on one machine; **Steam code never run** | `docs/STEAM_SETUP.md` |
| Three places with larger, growable kitchens and their own hazards | Done, tested | `docs/DESIGN.md` |
| Four restaurant types, 10 to 12 dishes each | Done, tested | `docs/dev/MENUS.md` |
| Machine parts (belts, arms, hoppers, valves, assemblers, tubes, order pads, dish return and more), 28 plans | Done, tested; whole services run by machines alone in three places and online | `docs/dev/MACHINES.md` |
| The Stocker feeds machines; two unattended days pass on Main Street | Done, tested (Main Street only) | `docs/dev/MACHINES.md` |
| 56 upgrades, plans in branches, paced gates | Done, tested; pacing not played | `docs/dev/UNLOCKS.md` |
| Career, milestones, medals, cosmetics, Franchise Tour | Done, tested | `docs/dev/PROGRESSION.md` |
| Guided first day, tips, checklist, Test Kitchen | Done, tested | `docs/dev/TEACHING.md` |
| Characters, world art, weather, effects, closer camera | Done; looked at in screenshots on a software renderer only | |
| Interface: logo, title screen, folding HUD, staged results, colour-blind cues, gamepad focus | Done, tested | `docs/dev/INTERFACE.md` |
| Sound (synthesised) and music | Wired and tested for triggering; **nobody has listened to it** | `docs/dev/AUDIO.md` |
| Performance harness, some fixes, loading card, lighter Low preset | Partly done | `docs/dev/PERFORMANCE.md` |
| Simulated crew and balance data | Baseline only; tuning not done | `docs/dev/BALANCE.md` |

## Known problems

1. **Balance: probably too hard.** Simulated crews in the Diner, Pizza
   Parlor and Bar lose 35 to 65% of their tables from day 2 or 3 and their
   rating sinks toward zero; the Coffee Shop is much easier (2% walk-outs).
   The simulated crews have faults of their own (crews of four to six
   sometimes hang), so the true size is unknown. See `docs/dev/BALANCE.md`.
   Until this is tuned, try the easier difficulty setting first.
2. **Starters are switched off** (`STARTER_CHANCE` 0 in
   `customer_manager.gd`): a guest who ordered a main, a starter and a drink
   had only two place settings and the table could never finish. The real
   fix is a third place setting or serving in courses.
3. Burnt food left in a fryer re-ignites it after each extinguish.
4. A burst of mixed coffee and latte tickets can put milk in one cup twice
   and stall a machine line.
5. The ticket assembler plus one valve per ingredient solves every line, so
   the plain assembler has little use.
6. Performance: script time in a six-player rush is about 9 to 11 ms on the
   shared test machine against a 6 ms target; memory grows about 4 MB per
   in-game day (cause not found).
7. Only Main Street has truck deliveries, so the unattended loop is proven
   there only.
8. Smaller items are listed in `docs/dev/FOLLOWUPS.md`.

## Not done

- Release work: translations, export presets, CI, credits and licence
  file, Steam extras (achievements, rich presence), a Godot 4.3 parse check.
- A final QA pass and bug hunt.
- Balance tuning to targets; the `balance_test` bands are unproven.
- Performance: hitch measurements after the fixes, Medium/High/Ultra costs.

## Only the owner can check

- Steam: needs the owner's app id and GodotSteam (`docs/STEAM_SETUP.md`
  lists every call that was written blind).
- LAN and online play across two real machines, with real latency.
- A real GPU and a Steam Deck: frame rate, the look of every preset (one
  blur bug appeared only with 2x anti-aliasing plus tilt-shift on the
  software renderer).
- A physical gamepad: feel, rumble, glyphs.
- Listening to every sound and the music.
- Human playtests: fun, confusion, difficulty, how a crew of six shares work.

## Verification of this build

Run on the final tree (software renderer, one shared 4-core machine):

- `tools/dev/gd.sh check`: 295 scripts, 0 failed.
- `tools/dev/gd.sh test all`: 26 suites, 4,283 checks. 25 suites pass with
  0 failures and 0 script errors. **`balance_test` fails 4 of 18**: day-one
  walk-outs 50% (limit 40%), rating 0.82★ (limit 0.85), takings $44 (limit
  $50), and one run at the bottom of the rating scale. These are the balance
  problem above, not a broken test; the suite stays red until it is tuned.
- 16 network tests (host and client processes on one machine): all pass.
- `tools/dev/render_check.sh`: pass, all four presets sharp in three places.
