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
