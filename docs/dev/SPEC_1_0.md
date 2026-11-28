# Mise en Chaos 1.0: build spec and ownership map

This is the working agreement for everyone building 1.0. Several people work
at the same time in separate working copies; the coordinator merges. Read
sections 1–3 and the section for your own package. Background reading:
`docs/PRODUCTION_AUDIT.md` (what is wrong today), `docs/ARCHITECTURE.md`,
`docs/CONTENT_GUIDE.md`, `docs/DESIGN.md`.

---

## 1. What 1.0 is

**The co-op restaurant game where the building is the puzzle.** Stock arrives
as crates, cold food spoils, plates run out, and the restaurant you lay out
and automate decides whether tomorrow is easier or harder.

The owner's requirements, in priority order:

1. **Controls are tight and intuitive.** Nobody should ever feel cheated by
   the controls. What is highlighted is what gets acted on. Inputs are never
   dropped. Nothing is lost by accident.
2. **Automation is a real puzzle, as much or as little as you want.** Many
   mechanical parts and upgrades to unlock; a restaurant can be run by hand,
   partly automated, or automated end to end. Kitchens can grow large enough
   to hold the machines.
3. **Each place feels unique and is fully playable and fun.** Main Street,
   the Dining Car Express and the Orbital Galley have different floor plans,
   different rules, different parts and different problems.
4. **It looks good with no artist.** All art stays procedural (built in
   code). The result must still look finished: lively, readable, polished.
5. **Online play through Steam, with LAN as the fallback.** No IP addresses
   for ordinary players.
6. **It has its own identity.** Never reference or imitate other games, in
   names, text, comments or docs.

Out of reach for this effort, and to be reported honestly rather than faked:
testing on a real graphics card, a Steam Deck or a physical gamepad; testing
Steam networking (needs the owner's Steam app); human playtests.

---

## 2. Rules for every package

**Working copy and git**
- You work in your own git worktree. Commit there, on the branch you find
  checked out. **Never push, never switch branches, never touch another
  worktree.** The coordinator merges.
- Commit messages: a short subject, a body that says what and why, ending with
  the two trailer lines given in your brief.
- Keep edits surgical. Do not reformat, reorder or rename things you don't
  own; that turns into merge conflicts for someone else.

**Ownership**
- Your brief lists the files and directories you own. Create new files
  freely inside them.
- You may make **small, additive** edits outside your area only where your
  brief says so, or where there is no other way to hook your feature in. Keep
  them to a few lines, mark them with `# hook: <your package id>`, and list
  every one in your hand-back.
- If you need a real change in someone else's area, don't make it. Describe
  it under "Requests for other owners" in your hand-back.

**Tooling** (works from any worktree; isolates saves and network ports)
- `tools/dev/gd.sh check` compiles every script. Run it before every commit.
- `tools/dev/gd.sh test <name>` runs one suite; `test all` runs every
  non-network suite. `tools/dev/gd.sh net <name>` runs a host and a client.
- `tools/dev/gd.sh shot out.png [--scenario=...]` takes a screenshot with a
  software renderer (slow: allow a minute). Look at the picture with the
  Read tool. Never judge a visual change without looking at it.
  `--quality=low|medium|high|ultra` picks the graphics preset (default high)
  and `--set=key=value` (repeatable) overrides one setting after it.
- `tools/dev/render_check.sh [outdir]` is the rendered regression check for
  graphics: it takes a gameplay screenshot at each of the four presets, measures
  the sharpness of the middle of the picture with ImageMagick and fails if a
  preset is out of focus, much softer than the others, or nearly one colour
  (about 6 minutes). Run it after touching `settings.gd`, the camera's
  depth of field, the lighting rig or any rendering project setting; the
  headless suites cannot see rendering.
- Engine: Godot 4.7.2, GDScript with static typing. Code must also parse on
  Godot 4.3 (avoid APIs newer than 4.3).

**Tests**
- Put your tests in a **new** suite, `tests/<package>_test.gd` + `.tscn`,
  modelled on `tests/tour_test.gd`. It must print `==== N checks, M failures
  ====` and exit non-zero on failure. Do not append to
  `tests/test_runner.gd`; only fix it where your change legitimately alters
  what it checks.
- Tests must not depend on luck: seed any randomness you rely on.
- Tests must not depend on the machine being quiet (everyone's runs share
  four cores). **Wait on conditions in simulated time, never on wall-clock
  sleeps or scene-tree timers**: `await TU.until(get_tree(), func(): return
  <thing happened>, 30.0, "the fries to be served")` (limit counted in
  physics frames, generous, and it names what it waited for when it gives up)
  and `await TU.sim(get_tree(), 2.0)` for "let 2 game seconds pass". Never
  `await get_tree().create_timer(x).timeout`, and never "after 7 s the thing
  is done". Why, and the helpers (`tests/test_util.gd`, read its header):
  physics drops steps when a frame is slow, so a timer can fire before the
  game has caught up. Check a new suite with `tools/dev/stress.sh <suite> 5`
  (runs it under CPU load).
- "Done" means: `check` passes, your suite passes, `test all` passes, and for
  anything visible you have looked at a screenshot.

**Code conventions**
- Match the surrounding code: tabs, typed variables, short doc comments
  (`##`) saying why.
- The host decides everything (`Net.is_authority()`); other players' screens
  follow. Anything a client's UI reads must be replicated.
- Content is data. New content goes through the seed (see contracts) and is
  generated into `resources/`.
- Player-facing text: plain, friendly, short sentences. No jargon.
- Performance: nothing new may loop over every entity every frame. Use
  signals, timers or registries.

**Hand-back** (your final message, under 450 words)
1. Worktree path, branch name and the commit ids you made.
2. What you built, in plain bullets.
3. Tests added and the exact result lines.
4. Every file touched outside your owned area, and why.
5. Requests for other owners.
6. Known gaps, risks and anything you could not verify. Be blunt.

---

## 3. Shared contracts

These are the extension points packages rely on. Wave 0 builds them; later
waves use them and must not work around them.

### 3.1 Saves (built by F1)
- Any node under `GameWorld/Systems` with `save_data() -> Dictionary` and
  `load_data(d: Dictionary)` is saved under its node name. `load_data` must
  accept `{}` and missing keys.
- Saves happen at **safe points** only: the start of a morning and the start
  of an evening. Quitting mid-service does not write; the game resumes from
  the last safe point and says so. There is no way to keep a day's money
  while replaying the day.
- `GameConst.SAVE_VERSION` goes up when the format changes, with a migration
  step in `SaveSystem`. Unknown ids are skipped with a warning, never a
  crash.

### 3.2 Network requests and shared state (built by F2)
- `Net.register_request(action: String, handler: Callable, opts := {})`.
  `handler(args: Array, from_peer: int)` runs on the host only. `opts` keys:
  `"args"` (an Array of `TYPE_*` constants, checked before the handler
  runs), `"host_only"` (only the hosting player may send it), `"phases"`
  (allowed `GameConst.Phase` values). Register in your own system's
  `_ready()`. Clamp every number yourself.
- `world.replicator.register_channel(key: StringName, apply: Callable)` for
  shared manager state; `world.replicator.publish(key, data)` as today.
- `Net.request(action, args)` from any peer, as today.

### 3.3 Stats, upgrades and blueprints (built by F4)
- `world.stats.mul(&"stat") -> float` (default 1.0) and
  `world.stats.add(&"stat") -> float` (default 0.0) answer "how much have
  upgrades, parts and today's story changed this?". Systems multiply their
  own base numbers by these. Stats are derived state: recomputed from owned
  upgrades on load and replicated.
- `UpgradeDef` has levels, a price per level and `effects` (stat → amount
  per level). Buying is `Net.request("buy_upgrade", [id])`.
- `BlueprintDef` unlocks one or more fixtures in the catalog. A fixture with
  a `blueprint` id is hidden until that blueprint is owned.
  `world.build.has_blueprint(id)`.
- Stat names in use are listed in `docs/dev/STATS.md` (F4 creates it; add a
  line when you add a stat).

### 3.4 Content seed modules (built by F4)
- `tools/dev/content_seed.gd` runs every script in `tools/dev/seed/` in name
  order. A module is a file `NN_topic.gd` with `static func run(s) -> void`,
  where `s` is the seed tool offering the existing helpers (`_item`,
  `_fixture`, `_recipe`, `_expansion`, ...). Add content in **your own
  module file**; don't edit another package's module.
- Regenerate with `tools/dev/gd.sh seed`, then commit the generated
  `resources/` files.

### 3.5 Input (built by F3)
- `Inputs.read(device) -> Dictionary` gives a player's buttons this frame.
- `Inputs.glyph(device, action) -> String` (and a drawable variant) gives
  the right on-screen prompt for that device. UI never hardcodes a key name.
- Bindings live in settings and can be changed by the player.

### 3.6 Settings (built by F5)
- `Settings.get_value(key)`, `Settings.set_value(key, value)`, signal
  `Settings.changed(key)`.
- The settings screen is tabbed. A package adds a tab with
  `SettingsPanel.register_tab(title: String, build: Callable)`.

### 3.7 Fixture components (existing)
- A fixture's behaviour is a `FixtureComponent` (`query`, `perform`,
  `server_tick`, `get_state`, `set_state`, `on_placed`, `on_lifted`,
  `status_text`). New machines are new components plus a `FixtureDef`.

### 3.8 As built (wave 0)

What the contracts above turned into. Use these names.

- **Saves.** `Saves.can_save_now(world)`, `Saves.save_game(world)` (refuses
  outside safe points: morning, results, evening), `Saves.save_now(world)`,
  `Saves.list_slots()`, `Saves.load_slot()`. Format v2; tests that need a
  save must first step the day to a safe point.
- **Requests.** `Net.register_request(action, handler, opts)` with opts
  `args`, `extra`, `host_only`, `phases`; built-ins live in
  `scripts/networking/requests.gd`. `Net.notify_peer(peer, text, kind)`,
  `Net.request_sender()`, `Net.is_hosting()`, `Net.dev_tools_enabled()`.
- **Channels.** `Replicator.register_channel(key, apply, snapshot := true)`
  (static: call it from your system's `_ready()`); built-ins live in
  `scripts/networking/channels.gd`.
- **Stats.** `world.stats.mul(stat)`, `.add(stat)`, `.set_source(id, {stat:
  {"mul": x, "add": y}})`, `.clear_source(id)`, signal `changed`;
  `FixtureComponent.stat_mul()/stat_add()`. All stats are listed in
  `docs/dev/STATS.md`, which also shows how to add a stat, an upgrade, a
  blueprint and a seed module.
- **Purchases.** `world.build.upgrade_level(id)`, `buy_upgrade(id)`,
  `has_blueprint(id)`, `buy_blueprint(id)`, `fixture_unlocked(fd)`, signal
  `purchases_changed`. Seed helpers `s._upgrade(...)`, `s._blueprint(...)`.
- **Seed modules.** `tools/dev/seed/NN_*.gd`; run `tools/dev/gd.sh seed`.
- **Settings.** `Settings.get_value/set_value`, signal `changed(key)`,
  `SettingsPanel.register_tab(title, build)`. Flags for other systems to
  honour: `Settings.reduce_flashing()`, `Settings.colorblind_assist()`,
  `Settings.pause_on_focus_loss()`, `shake_scale`.
- **Dev tools.** `tools/dev/gd.sh shot` accepts `--quality=`, `--tab=`,
  `--settings=N`, `--bought`, `--scroll=`.

---

## 4. The program

Five waves. A wave's packages run in parallel; the coordinator merges,
runs every suite and reviews screenshots before the next wave starts.

| Wave | Package | What | Owns |
|---|---|---|---|
| 0 | **F1 Saves** | Safe, versioned saves; slots | `scripts/systems/save_system.gd`; `make_save`/`load_save` in `game_world.gd`; `save_data`/`load_data` in `day_manager.gd`; `tests/save_test.*` |
| 0 | **F2 Net core** | Request registry and validation, handshake, cheat gating, robustness | `scripts/networking/`; `scripts/ui/debug_panel.gd`; host/join functions in `main.gd`; `tests/net_*` |
| 0 | **F3 Controls** | Movement, targeting, buffering, devices, rebinding, glyphs | `scripts/player/`; `scripts/interaction/`; `[input]` in `project.godot`; `scripts/ui/player_chip.gd`; `scripts/ui/controls_panel.gd`; `tests/controls_test.*` |
| 0 | **F4 Stats** | Stats, levelled upgrades, blueprints, seed modules | `scripts/systems/stats.gd`; `scripts/resources/upgrade_def.gd`, `blueprint_def.gd`; purchases in `build_manager.gd`; `scripts/ui/catalog_ui.gd`; `tools/dev/content_seed.gd`, `tools/dev/seed/`; `tests/stats_test.*` |
| 0 | **F5 Settings** | Display and quality settings, tabbed settings screen, loading screen | `scripts/systems/settings.gd`; `scripts/ui/settings_panel.gd`; `scripts/world/lighting_rig.gd`; `scripts/camera/`; `[rendering]`/`[display]` in `project.godot`; `tests/settings_test.*` |
| 1 | **A1 Machines I** | Belts, arms, hoppers, hatches: moving things | automation components, their models and seed module |
| 1 | **L1 Places** | Unique floor plans, rules and kitchen growth per place | `data/layouts/`, `scripts/themes/`, location seed module |
| 1 | **C1 Menus** | Growing menus, new dishes, the cookbook, desserts | recipe/ingredient seed module, food models, plating |
| 1 | **N2 Online** | Steam + LAN transports, lobby screen, responsive actions | `scripts/networking/` |
| 1 | **P1 Progress** | Crew-size scaling, career goals, profile, medals | new progression systems, results screen |
| 2 | **A2 Machines II** | Assemblers, serving, dish return: finishing a dish | automation components |
| 2 | **U1 Upgrades** | The full upgrade and blueprint trees, per-place parts | upgrade/blueprint seed module |
| 2 | **T1 Teaching** | Guided first day, tips log, test kitchen | tutorial system and UI |
| 2 | **V1 Characters** | Models, animation, expressions | `scripts/art/character_rig.gd` and friends |
| 2 | **V2 World** | Surfaces, lighting, weather, effects, surroundings | shaders, world models, effects |
| 3 | **V3 Interface** | HUD, menus, results, logo, glyph art | `scripts/ui/` |
| 3 | **B1 Balance** | A competent test player, tuning every place and crew size | bot, numbers |
| 3 | **Q1 Performance** | Frame-time and hitch fixes | cross-cutting, coordinated |
| 3 | **S1 Sound** | Regenerated sound and music per place | `tools/audio/`, `audio/` |
| 4 | **R1 Release** | Translation tables, accessibility, export, Steam extras, credits | cross-cutting, runs alone |
| 4 | **Q2 Final QA** | Bug hunt, fixes, docs | cross-cutting |

Detailed briefs for waves 1–4 are written when the wave before lands. The
headline requirements below are fixed, so wave 0 can build the right hooks.

---

## 5. Requirements by area

### 5.1 Controls (F3, then N2 for online)
- **Fairness rules** (each one gets a test):
  1. The highlighted target is exactly what a press acts on, on every peer.
  2. A press made up to 150 ms before it becomes valid still happens.
  3. Targeting is stable: no flicker between two candidates; the one you
     face wins; ties go to the one you targeted last.
  4. Nothing acts through a wall.
  5. Putting something down never destroys it: if the spot is taken, it goes
     to the nearest free spot.
  6. Anything destructive (the bin) needs a deliberate action and tells you
     what it will do.
  7. Hold-to-work progress is kept if you let go or get bumped.
  8. Players can't get stuck on corners, each other or doors.
- **Movement:** responsive start and stop, smooth sliding along counters, a
  radial stick deadzone, a short dash on its own button with a brief
  cooldown, and consistent speed in every direction.
- **Co-op verbs:** toss the held item forward with gentle aim assist (to a
  teammate's empty hands or a free surface), and a ping with empty hands.
- **Devices:** any device can be player one. Press to join, hold to leave.
  A joining online player can use a gamepad and bring couch partners.
- **Options:** rebind every action for keyboard and gamepad; hold or toggle
  for long actions; stick deadzone; vibration on or off.
- **Prompts** always show the real binding for the device in use.

### 5.2 Automation (A1, A2, U1)
The goal is a dish that goes from crate to table untouched, built from
understandable parts, with real layout decisions.

- **Moving:** belts (with speed tiers), corners that read clearly, arms,
  long arms (reach two cells), splitters, mergers, a bridge so belts can
  cross, wall hatches between rooms.
- **Feeding:** hoppers that hold a crate and release one unit at a time; a
  cold hopper; a plate and mug dispenser.
- **Deciding:** filter arms (take only one kind), sorters, a ticket reader
  that makes machines work to today's orders instead of flat out.
- **Making:** auto-chopper, auto-mixer, cookers that release food at the
  right moment, drink machines that release only a full pour, an assembler
  that plates a chosen dish, and a ticket assembler that plates exactly what
  each ticket asks for.
- **Serving and returning:** a dining-room belt that seated guests take
  their own dish from; a pass where the waiter picks up finished plates;
  table ordering pads; a dish-return belt into the washer and back to the
  racks.
- **Per-place parts:** at least two parts that exist only in each place
  (for example pneumatic tubes in orbit).
- Every machine shows what it is doing and why it is stuck. Jams are
  visible and fixable. Machines never destroy items.
- **A test kitchen:** a sandbox with no guests and free parts for trying
  layouts.

### 5.3 Upgrades and unlocks (F4, U1)
- At least 30 upgrades with levels, in clear families (kitchen, service,
  supply, building, staff, machines), each with a visible effect.
- A blueprint tree for parts: early pieces cheap, later pieces gated by
  stars and by earlier blueprints, so there is always a next thing.
- Late-game money always has somewhere worthwhile to go.

### 5.4 Places (L1)
- A different floor plan in each place, not three rooms in a row every time.
- Each place has its own rules, its own parts, and its own problems. Any
  hazard is announced at least five seconds ahead, never takes control of
  your character away, and can be prevented or softened by something you
  can buy.
- **Kitchen growth:** every place can grow its kitchen in at least three
  steps to 150 cells or more of kitchen floor, plus dining growth.
- Guest paths, deliveries, staff and machines all work in every place at
  every size. Each place and restaurant type pair is covered by a test.

### 5.5 Menus (C1)
- Each restaurant type grows from 3–4 dishes to at least 10, added by the
  player's choice over time. More dishes draw more guests and pay better,
  and cost complexity.
- Starters, mains, desserts and drinks. Some tables order dessert as a
  second round.
- Every dish has a model, an icon, a recipe-book page and can be automated
  with the parts in 5.2.

### 5.6 Progression (P1)
- Guest numbers and patience scale with the number of players, so one
  player and six players are both busy and both able to cope.
- Career has milestones, a way to fail that can be recovered from, and an
  ending per restaurant, after which play can continue.
- A profile that outlives restaurants: medals per place and type, stats,
  cosmetic unlocks.
- Runs differ: a random seed per restaurant.
- The Tour reaches the busy game and can continue endlessly.

### 5.7 Look (V1, V2, V3)
- Characters are readable and expressive at the normal camera distance.
- Surfaces have detail; lighting has mood; each place has motion and
  weather around it; events like fires fill the screen.
- The interface has a logo, a results screen with a sense of occasion, and
  no empty boxes.
- Quality presets keep it smooth on modest hardware.

### 5.8 Online (F2, N2)
- A transport layer with three back ends: Steam (lobbies, invites), LAN
  (automatic discovery, no typing) and direct address as a last resort.
- Steam code is written against GodotSteam and switched on only when it is
  present, so the game runs without it.
- Actions feel immediate at 150 ms of delay.
- Dropped players can rejoin; everyone is told clearly what happened.
