# Production audit: Mise en Chaos v0.7.0

*Audited 28 November 2026 at commit `e54ba67`. The plan that follows from
this is in [PRODUCTION_PLAN.md](PRODUCTION_PLAN.md).*

## Verdict

**This is a sound, well-tested prototype with a real hook, and it is not yet
a product.** The foundation is better than most projects at this stage:
everything passes its tests, the same code runs solo, couch co-op and
online, and the three settings look like nothing else in the genre.

Four things stand between it and something people would pay for and
recommend:

1. **There is about 45 minutes of game.** Each restaurant has three or four
   dishes that never change, and everything is unlocked by day four.
2. **The promised late game doesn't exist.** The pitch is building and
   automating a restaurant; no dish can actually be automated from start to
   finish.
3. **Ordinary players can't play it online, and can lose their save.**
   Joining needs an IP address and port forwarding, and a damaged save file
   is silently replaced with a new game.
4. **Nobody outside has played it.** Every statement about fun, including
   mine below, is untested on real players.

None of these is a reason to stop. All of them are known kinds of work.

## Scorecard

| Area | State | One-line reason |
|---|---|---|
| Stability and tests | **Strong** | 452 automated checks pass, no script errors |
| Architecture | **Strong** | Data-driven, one code path for solo, couch and online |
| Identity and hook | **Promising** | Three settings, logistics, the Paper, the Tour; hook only half delivered |
| Look | **Workable** | Consistent and readable; reads as a prototype up close |
| Feel | **Unknown** | Snappy on paper; never tested by hand or on a gamepad |
| Content volume | **Weak** | 11 recipes total, all available on day one |
| Progression | **Weak** | No goals in Career, nothing persists between runs |
| Balance | **Weak** | Ignores player count; one restaurant earns half as much |
| Onboarding | **Weak** | Twelve pop-ups that disappear after nine seconds |
| Online play | **Not shippable** | Direct IP only; unvalidated requests; no gamepad for joiners |
| Saves | **Not shippable** | Can be lost silently; loading replays the day |
| Settings and accessibility | **Weak** | Seven settings; no rebinding, no quality options |
| Audio | **Placeholder** | Every sound and track is synthesized by a script |
| Translation readiness | **Missing** | No text is set up for translation |
| Release packaging | **Missing** | No export setup, build pipeline, Steam features or credits |

## How this audit was done

- **Ran it.** All four headless test suites, a performance probe of a busy
  service, bot-played days, and fresh screenshots of the menu, service,
  close-ups, a fire, results, the catalog, the train and the station.
- **Read it.** Four independent code reviews: networking; saves, settings,
  input and accessibility; content and balance; code health and performance.
  I re-checked their most serious claims in the code myself.
- **What I could not do, and it matters:**
  - Play it with my hands. Feel is judged from code and pictures.
  - Run it on a real graphics card, a Steam Deck or a gamepad. Rendering
    here is done in software, so I have no real frame rates.
  - Watch a person play. The bot that plays test days is a poor cook and
    says little about human difficulty.
  - Research the market. No sales, pricing or wishlist figures are used.

---

## What's good (protect these)

- **It works and stays working.** 250 + 129 + 54 + 19 checks pass across
  the four suites in about two minutes, with zero script errors. The code
  has no leftover "to do" markers. This is rare and valuable: it means
  changes can be made quickly without breaking things.
- **A clean core design.** The host decides everything and other players'
  screens follow, so solo, couch and online behave the same. Content is
  data. A restaurant builds in under half a second.
- **Three settings that are different games, not skins.** A truck delivers
  on Main Street; the train shops at station markets with a departure
  whistle; the station grows and prints its food. In screenshots these are
  instantly distinct, which is what a store page needs.
- **Physical logistics.** Crates you carry, cold food that spoils, plates
  that run out. This is the real difference from the rest of the genre.
- **Readable orders.** Paper tickets with pictures of exactly what to make
  are clear at a glance, and food models read well even when small.
- **Original pieces with a voice:** the Morning Paper, the Franchise Tour,
  the supplier's rep, the menu board.
- **Light on the processor.** In a busy service (4 players, 4 staff, about
  20 guests, every expansion) the game's own logic took about 2 ms of
  frame time plus 2–4 ms of physics on the test machine, with about 550
  draw calls and 370,000 triangles. Those are modest numbers.

---

## How it looks

**At a glance: pleasant, consistent, clearly its own palette.** The cutaway
diorama, cream paper UI and slab headings hold together. The train and the
station are the strongest images in the game.

**Up close: charming.** The blocky characters have personality and the food
is appetising.

**Where it falls short of a paid game:**

- **The charm is invisible in normal play.** At the default camera a
  character is roughly 40 pixels tall on a 900-pixel-high screen. The
  personality seen in close-ups never reaches the player.
- **Flat and still.** No textures or surface detail, large plain counters,
  an empty grey sky, almost nothing moving that isn't a person. It reads as
  a clean prototype.
- **Events don't look like events.** A kitchen fire is a few pixels of
  flame. In a game sold on chaos, disasters should fill the screen.
- **All three interiors share one floor plan:** dining room, kitchen and
  storage in a row. The outsides differ; the place you actually work in
  doesn't.
- **Rough edges in close-up:** plates overhang table edges, a seated guest
  sinks into a chair, the delivery truck parks at an odd angle.
- **UI gaps:** the player panel at the bottom is an empty white box most of
  the time; pop-up messages stack down the right side over the restaurant;
  the results screen is a ledger with no sense of occasion; the title
  screen has no logo and its footer advertises "debug tools".
- **Small text.** Labels of 12–15 pixels shrink to about 10–12 on a Steam
  Deck screen.

## How it feels

**On paper, responsive:** walking at 4.5 m/s, sprinting at 6.4, with fast
acceleration and stopping. Actions have sounds, pop-ups and coins.

**What's missing for co-op feel:**

- No way to pass or throw anything to another player, no dash, no ping.
  These are the moments co-op players laugh at and clip.
- Almost everything is "hold the button", with no alternative.
- Feedback is thin: five uses of screen shake in the whole game and no
  controller rumble.
- Online, an action waits for the host's reply before anything happens.
  From the code I estimate roughly a quarter-second delay on a 150 ms
  connection, and the host may pick a different target than the one
  highlighted on your screen.
- All audio is placeholder, and sound is half of feel.

I can't tell you whether it's fun to hold. That needs hands and a gamepad,
and is the first thing the plan tests.

## How it plays

**The loop is good.** Prep against a clock, a predictable rush, a calm
evening of building and ordering. The day has a shape, and the evening
gives the day's money a purpose.

**The first session will confuse people.** Teaching is twelve one-time
pop-ups on day one, each visible for nine seconds, with no way to read them
again. A new player has to learn crates, cold storage, cooking stages,
plating, tickets, washing and ordering supplies in their first ten minutes.

**It runs out fast.** One day lasts 9–12 minutes. A restaurant's whole menu
is available on day one, and the last piece of equipment unlocks on day
three. After about 45 minutes a player has seen everything one restaurant
offers; after 5–6 hours, everything in the game.

**It doesn't adapt to who's playing.** Guest numbers depend on the day,
your stars and the difficulty setting. They ignore the number of players.
By the game's own formula a diner crew makes about 2.7 dishes a minute on
day one and about 12 at the cap, whether one person is playing or six.

**Money stops mattering.** A reviewer's estimate, assuming flawless
service, has a diner earning about $175 on day one and $830 by day
fourteen. Everything useful costs about $5,500 in total and is affordable
by about day twelve. After that cash piles up. You also can't fail: debt is
allowed and guests never drop below three groups.

**Career has no destination, and the Tour never gets busy.** Career is
"as long as you like" with no milestones. The Tour is twelve days whose day
counter resets at each place, so it only ever shows the quiet first four
days.

**Runs repeat.** The Paper, the deals and the goals are all derived from
the day and the restaurant's name. The same name gives the same run.

**A warning sign from the test bot.** A simple scripted player ran two days
alone. In the Main Street diner it lost 4 groups on day one and 3 on day
two, and its rating fell from 1.0 to 0.33 stars. In the coffee shop on the
train it lost 5 of 8 groups, then 8 of 9, ending on 0.12 stars. The bot is
a clumsy cook, so this is a hint and not proof. What it does show is that
once service slips, walkouts push the rating down quickly and nothing in
the game helps a struggling player recover.

---

## What must change before anyone outside plays

These can destroy progress or be abused. I checked each in the code.

| Problem | What happens | Where |
|---|---|---|
| Saves are written in place with no backup | A crash while saving, or a damaged file, loses the restaurant: the game silently starts a new one and the next autosave overwrites the old file | `save_system.gd:26-55`, `main.gd:124-139` |
| Loading always restarts the morning | Quit during service and the day replays with the money kept; quit in the evening and the day replays | `day_manager.gd:49-54` |
| Old saves aren't upgraded | The save format number has never changed; a removed restaurant type or place would crash on load | `save_system.gd:68-77`, `game_world.gd:113-121` |
| Cheat panel ships to everyone | F1 gives money and can delete the save; any online player can trigger its commands on the host | `debug_panel.gd:64-67`, `net.gd:220` |
| Online requests aren't checked | A modified client can order a negative number of crates and be paid for it, end the host's tour (deleting the save) or overwrite the save | `net.gd:201-220`, `delivery_manager.gd:172-177` |
| A gamepad can't be player one | Player one is always the keyboard; an online joiner can only use the keyboard, and only one person per joining computer can play | `main.gd:140`, `net.gd:25` |
| No version check when joining | Mismatched builds connect and then misbehave or crash | `net.gd:124-136` |
| Two-keyboard clash | Player one's sprint and player two's "use" are both Shift | `input_manager.gd:21,25` |

## What must change before selling it

**Online**
- Joining needs an IP address typed into a box, and the host needs port
  forwarding. Many home connections can't do that at all. There are no
  invites, lobbies or Steam networking.
- Movement from other players is trusted completely, so a modified client
  can teleport.
- If the host drops, everyone is sent to the menu; there is no rejoin, and
  joiners keep no save. The game autosaves only once a day.
- Purchased upgrades aren't sent to other players, who see them as still
  for sale. Low-stock warnings only appear for the host.
- Tests cover one host and one joiner on the same computer, nothing more.

**Settings, input and accessibility**
- Seven settings exist: three volumes, fullscreen, tilt-shift blur, sharp
  shadows and difficulty. Missing: resolution, quality presets, V-sync,
  frame cap, key and controller rebinding, text size, colour-blind help,
  reduced shake.
- Button hints show Xbox letters only. "R: recipe book" shows even to
  gamepad players.
- Tables are told apart by cloth colour alone, and the cooking ring is
  green against red.

**Performance on modest hardware**
- The most expensive graphics options are always on: 4× anti-aliasing,
  full-resolution ambient shadowing, depth-of-field blur, a very large
  shadow map. There is one renderer and no quality presets. On a Steam
  Deck or a laptop without a dedicated card this is the likely bottleneck.
  This is a prediction from the settings, not a measurement.
- First-time hitches: meshes and icons are built the first time they are
  needed, including a new dish picture in the middle of service. There is
  no loading screen.

**Translation**
- No text is set up for translation: roughly 630 pieces of text in code and
  about 300 in data files. Sentences are glued together in ways that don't
  translate. The display font covers Latin letters only.

**Release basics**
- No export configuration, no automated builds, no licence file, no credits
  screen, no achievements or cloud saves, no crash reporting.

**How the project is built**
- All art, all UI and every new ingredient's model are written in code.
  That has kept things consistent and fast so far, and it means an artist
  or designer can't change anything without a programmer.
- Tests depend on timing and aren't seeded, and nothing tests menus,
  gamepads, old saves or long sessions.

## What's missing as a game

Ranked by how soon a paying player would notice:

1. A menu that grows; courses and desserts.
2. Something to unlock after day four.
3. Difficulty that fits one player and fits six.
4. A goal, milestones and a way to fail in Career.
5. Anything that carries over between restaurants: unlocks, cosmetics, a
   profile.
6. Things to spend late money on. Only two upgrades exist.
7. Automation that can finish a dish, plus a place to test layouts.
8. More than one layout per place, and real variety between runs.
9. A Tour that reaches the busy game.
10. Co-op verbs: pass, throw, ping, emotes.
11. A real tutorial.
12. Parity between the places: the train has one expansion and the station
    two, against Main Street's five.

## Corrections to our own material

- The README lists a **Dish Room** expansion. It is defined in the data but
  no location sells it.
- The title screen footer tells players about the debug panel.
- The project file declares Godot 4.3 while it is developed on 4.7. Pick
  one supported version and say so.

---

## Appendix: the numbers

**Size**

| | |
|---|---|
| Game scripts | 126 files, 23,039 lines |
| Tests and tools | 3,436 lines |
| Scenes / data files | 62 / 171 |
| Audio | 62 sound effects, 5 music tracks, all synthesized |
| Art assets | 4 font files, 6 shaders; no models or textures (all built in code) |

**Tests run for this audit**

| Suite | Result |
|---|---|
| Main gameplay day | 250 checks, 0 failures |
| Restaurant types | 129 checks, 0 failures |
| Places (train, station) | 54 checks, 0 failures |
| Franchise Tour | 19 checks, 0 failures |
| Network (host + joiner) | 4 tests, all pass (basic sync, train, Tour, Paper and deals) |

**Performance probe** (4 players, 4 staff, about 20 guests, 52 fixtures,
all Main Street expansions)

| | Quiet morning | Busy service |
|---|---|---|
| Draw calls | 258 | 534–549 |
| Triangles | 186,000 | 370,000 |
| Scene nodes | 912 | about 1,700 |
| Game logic per frame | — | about 2 ms |
| Physics step | about 1–5 ms | about 2–4 ms |
| World build time | 0.35–0.46 s | |

Frame rate on real hardware was not measured.

**Content**

| | Count |
|---|---|
| Recipes | 11 (Diner 4, Coffee Shop 4, Pizza 3, Bar 4; some shared) |
| Ingredients | 20 supplies |
| Equipment | 45 (17 appliances, 14 service, 4 furniture, 4 decor, 3 storage, 3 automation) |
| Guest types | 13 |
| Restaurant types / places | 4 / 3, one layout per place |
| Expansions | 8 reachable (Main Street 5, train 1, station 2) |
| Upgrades | 2 |
| Staff | 4 |
| Disasters | 8 |
| Daily goal types | 5 |
| Morning Paper stories | 10 |
| Unlock days | recipes: all day 1; equipment: 7 on day 2, 2 on day 3 |
