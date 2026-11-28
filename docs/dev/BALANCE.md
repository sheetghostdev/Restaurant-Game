# Balance: a simulated crew, and what it says

Package B1. Nobody has played this game yet, so every number in it was
reasoned. This package builds a simulated crew that plays real days through
the real rules, runs a matrix of restaurants with it, reports what it saw and
tunes a few numbers on that evidence. **A bot is not a person**: read
"What the simulation can and cannot show" before trusting any table here.

Code: `tools/dev/playtest/` (the crew, the runner, `summarize.py`),
`tests/balance_test` (the regression test), `tests/soak_test` (now played by
the crew). Data: `docs/dev/balance_data/*.csv` (one row per simulated day).

---

## 1. The simulated crew

**Bodies.** Each bot drives a real `PlayerCharacter` (player slots 2-6 are
added with `GameWorld.add_local_player`, so the game plans the day for the
real crew size). It walks by setting the stick (`input_move`) towards the
next waypoint, so it moves at the real walking speed with the real
acceleration, collisions and corner nudges, carrying heavy crates slowly.
Paths are planned over the floor plan's own cells and walls (cell centre to
cell centre, so corners are never cut through a wall) and step round crates
and boxes standing on the floor, which the shared nav grid doesn't know.

**Hands.** It acts only through `InteractionSystem._perform(target, player,
verb, delta)` on a target it can reach (`can_reach`, within about a cell),
which is exactly what a GRAB or USE press does; holds call it every physics
frame with the frame's delta for as long as the work takes (chopping,
washing, whisking, blending, shaking, cutting, scooping, lifting a pasta
basket, stirring, repairing, wiping). The bin waits out its hold. The mop
and extinguisher are used by holding USE (`in_use`), which the interaction
system turns into `use_tool`, as for a person. Unpacking a bought appliance
is `BuildManager.try_unpack`, the call a GRAB with a package makes. Nothing
is teleported, spawned or moved by the crew itself.

**Cooking from data.** `PlaytestCook` reads only item and recipe fields:
a component is *poured* (a drink machine fills the cup: coffee, soda, beer,
ale), a *portion* of a batch (soup, slices, scoops, muffins, shakes,
cocktails), *cooked* loose on its heat (patties, fries, toast, pasta,
calzones, onion rings), *cooked on the plate* (pizza dough, tiramisu,
nachos), a *waffle* (batter, flipped at the beep) or *by hand*; a raw thing
comes from a *crate*, a *chop*, a *board* (coat or fold), a *shell* filled
by hand, a *bowl*, a *station* (pot, pan, blender, shaker) or a *scoop*.
No dish is named anywhere in the crew's code. A dish job starts the long
cooks first, does the cold prep meanwhile, keeps an eye on the heat (takes
food off when done, flips, lifts), then takes a plate or cup and puts it
together (layered dishes in order; otherwise whatever is done on the heat
first, melting things last, pours last), cooks it whole if it needs that,
and serves it to the guest who ordered it.

**The rest of the job.** Taking orders, serving, clearing tables into the
sink, washing and racking, wiping tables, mopping, emptying the bin, putting
out fires (and binning what caught fire), repairing, unloading the truck
into shelves and fridges (the quickest-spoiling food in the cold, swapping
a slower one out), refilling drink machines, loading ice-cream tubs, keeping
a couple of chopped extras ready, buying at the train's stalls, setting the
station's planters and the food printer, rush-ordering what ran out.

**Sharing the work.** A crew picks each bot's next job from one priority
list (fire, food about to burn, orders, dishes for the oldest ticket,
clearing when guests queue, washing when plates run low, ...), with a lean
by role for crews of two or more (cook / front / back) and nearest first.
Tickets, tables, appliances, counters and batches are claimed so two bots
never do the same thing.

**Human limits** (`PlaytestBot.SKILLS`):

| Skill | Reaction before a press | Reading an order | Forgets food on the heat | Wrong extra | Walks the long way | Pause between jobs |
|---|---|---|---|---|---|---|
| expert | 0.18 s | 0.7 s | never | never | never | 0.2 s |
| average | 0.35 s | 1.4 s | 8% of cooks, 3-8 s late | 4% of dishes | 10% of walks | 0.45 s |
| novice | 0.65 s | 2.6 s | 20% of cooks, 3-8 s late | 10% of dishes | 25% of walks | 0.9 s |

(each time ±40%). A novice also doesn't prep ahead during service.

**Deterministic.** All of the crew's choices come from its own seeded
generators; the game's dice are seeded by the run seed each morning. Run with
`--fixed-fps 60` (the runner does) two runs of the same cell give the same
rows, **except** when a bot ends up wedged between crates: the physics then
resolves contacts in an order that differs between processes, the footstep
sounds drift and the global dice with them. With the crate-aware paths that
is now rare.

**What it cannot do** (honestly): it doesn't build machine lines (the plans
can be bought; nothing places belts or arms); it doesn't rearrange the
kitchen beyond fitting a bought appliance against a wall; it doesn't use the
Morning Paper (it bins it: every run is an ordinary day, so cells compare on
equal terms); it cooks one dish at a time per bot (it doesn't batch two
tickets' patties on two grills); it doesn't hire staff unless a crew of one
or two keeps losing a quarter of its tables (it never did); its logistics
(perishables, crates, plates) are cruder than a good player's.

## 2. The buying policy

`PlaytestBuyer`: each evening, tomorrow's ingredients are today's use scaled
to tomorrow's planned guests, plus a quarter, less what keeps till tomorrow
(food that spoils counts only if it is in a fridge); on the train the same
list is bought at the depot's stalls in the morning; on the station the
planters are set to the most-used crops. Then **one** purchase, keeping back
the next delivery, the next rent if it is due within two days, and $60:

1. a dining room, when yesterday's wanted guests were more than the seats;
2. a fridge, when the menu has more kinds of quick-spoiling food than cold
   places (or food spoiled today for want of one);
3. after a good day (under 15% walkouts), at most every other day, the
   cheapest dish it can learn and cook, buying and fitting the appliance it
   needs; a learned dish that failed three times today comes off the menu;
4. the cheapest open upgrade from a "hands first" list (UNLOCKS.md section 2:
   knives, welcome, scrubbers, door snacks, bin bags, shoes, burners, racks,
   quick bills, uniforms, loyalty card, more plates or cups while short...);
5. a helper, for a crew of one or two losing a quarter of its tables two
   days running.

A bank loan is taken when it is offered. No machine lines (see above).

## 3. What was run

Speed 8 (8 physics steps of 1/60 s per frame), Normal difficulty, buying
policy on. Baseline: `matrix_a.txt` + `matrix_b.txt`, 18 cells, 61 days,
4330 s wall (A 2875 s and B 2439 s in two processes), every place × type
pair at least once, crews 1/2/4/6, average and novice, Diner Main Street solo
14 days and crew of four (stopped by the bank: closed on day 10).
Data: `balance_data/before_a.csv`, `before_b.csv`. A first tuning trial
(below) ran 6 cells, 33 days: `balance_data/trial_step1_*.csv`.
**Not run:** the trial on Main Street crew-2 type cells, the second tuning
step, any re-run after it.

Wall time per simulated day: solo Main Street 40-55 s, crew of four 80-120 s,
train 70-100 s, station 90-180 s (the station world is slow even idle).
**Results depend on the time scale:** speed 4 and 8 give identical rows,
speed 1 and 16 do not (day one solo: $95.8 / $107.3 / $107.3 / $126.7 at
1 / 4 / 8 / 16, same groups). Some game code runs per rendered frame, not
per physics step; compare runs only at one speed.

## 4. Findings (simulation)

| place | type | crew | skill | days | served | walk-outs | share | rating end | best | income/day | cash end | idle |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Main St | diner | 1 | average | 14 | 40 | 27 | 40% | 0.36 | 0.97 | $90 | $926 | 15% |
| Main St | diner | 1 | novice | 8 | 20 | 17 | 46% | 0.27 | 0.90 | $76 | $485 | 13% |
| Main St | diner | 2 | average (3 seeds) | 3-4 | 45 | 24 | 35% | 0.20-0.60 | 1.23 | $148-185 | | 16-35% |
| Main St | diner | 4 | average | 10 | 29 | 55 | 65% | 0.00 | 1.06 | $108 | closed | 32% |
| Main St | diner | 6 | average | 3 | 26 | 11 | 30% | 0.27 | 1.38 | $357 | $1099 | 40% |
| Main St | coffee shop | 2 | average | 4 | 44 | 1 | 2% | 2.22 | 2.22 | $207 | $1231 | 45% |
| Main St | pizza | 2 | average | 4 | 10 | 14 | 58% | 0.03 | 0.86 | $130 | $470 | 29% |
| Main St | bar | 2 | average | 4 | 14 | 14 | 50% | 0.00 | 1.04 | $140 | $496 | 30% |
| Express | diner/coffee/bar | 2 | average | 3 | 26-38 | 9-13 | 19-33% | 0.14-1.02 | 1.40 | $248-385 | | 26-36% |
| Express | pizza | 2 | average | 3 | 2 | 31 | 94% | 0.00 | | $39 | $83 | 67% |
| Orbital | all four | 2 | average | 1 | 5-8 | 0-1 | 0-17% | 1.04-1.26 | | $114-248 | | 34-67% |

1. **Struggle, not spiral to zero by money: by rating.** Every Diner, Pizza
   and Bar crew loses 35-65% of its tables from day 2-3 on; walk-outs cost
   0.12★ each against ~0.025★ per happy table, so the rating sinks to the
   bank's 0.25★ line (warnings, loan, one closure) while cash stays
   $400-1200. Rent ($80 every 3 days, ~30% of a solo's takings) is felt but
   never the cause. Nearly all walk-outs are tables **waiting for food**
   (trial runs: 0 at the door, ~1% waiting to order).
2. **Three-dish deadlock (game bug).** A guest with main + starter + drink
   has two place settings; the third dish can never be put down, the table
   never finishes and walks out. Seen 15-37 times a day in Diner/Pizza.
   Stop-gap kept: `STARTER_CHANCE` 0.2 → 0.
3. **Type balance is off:** Coffee Shop earns ~40% more than the others on
   equal terms (2% walk-outs, 2.2★ by day 4); Diner/Pizza/Bar struggle.
4. **Crowds idle on day one, then drown:** busy share day one: four 48%,
   six 34% (targets 60% / 50% not met); by day 2-3 queues at the one fryer
   and the sink exceed 100-400 s.
5. **Train boarders** add 2-3 groups at each of 3 stops (6-9/day, any crew)
   on top of the plan: a crew of two sees 13-17 groups for 6 planned.
6. Hazards: 11 fires and 35 burnt items in 61 days, none ended a run; but
   burnt food left in a fryer re-ignites it after every extinguish (game bug).
7. Solo throughput measured 1.7 dishes/min (novice 1.3), below the 20
   dishes per service PROGRESSION.md assumes.

The first trial (solo share 0.70→0.62, growth 0.16→0.12, rating per happy
table ×0.09→×0.13, train demand 0.6, no starters) did **not** lower the
walk-out share (solo 40%→44%, four 65%→68%) and was reverted except the
starter stop-gap. A second step (food patience 75→95 s, solo patience
1.25→1.40) was **not run** and is not applied.

## 5. Bot faults (not evidence about the game)

Pizza on the train fails: crates bought at the stalls are left past the
coach door when it locks. Bots of a crew of four or six sometimes hang (a
job's coroutine never resumes): the crew-of-four 14-day baseline had days of
"idle 1.00". A watchdog that restarts a hung bot was added and is **not run**.

## 6. Not run / for a human playtest

Tuning to the targets, the balance_test bands, soak on the new crew and
`test all` were not run. For people: (1) how long a table of four waits for
food before a person gives up; (2) dishes per minute alone on day 1 and day
5; (3) whether the Coffee Shop feels easier; (4) whether a crew of six has
work on day one; (5) whether train boarders swamp a crew of two.
