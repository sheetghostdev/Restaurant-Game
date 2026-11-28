# Teaching: the guided first day, tips, the checklist and the test kitchen

Package T1. How the game teaches itself, how to change what it says, and the
test kitchen.

Code:

| File | What |
|---|---|
| `scripts/systems/guide_script.gd` (`GuideScript`) | The script, as data: the walkthrough steps and the "first time" tips, built from the restaurant type and the place |
| `scripts/systems/tutorial.gd` (`Tutorial`, node `GameWorld/Systems/Tutorial`) | Runs the script on the host, holds the clock, shares the current step |
| `scripts/systems/guide_memory.gd` (`GuideMemory`) | What this player has seen, in `user://guide.json` (guided day done/skipped, tips seen, the tips log) |
| `scripts/ui/guide_text.gd` (`GuideText`) | Button tokens → the real binding for the reader's device |
| `scripts/ui/guide_card.gd` (`GuideCard`) | The step card and the marker in the world |
| `scripts/ui/guide_checklist.gd` (`GuideChecklist`) | "To do": today's two or three things |
| `scripts/ui/guide_tips_log.gd` (`GuideTipsLog`) | The tips log, and the pause menu's buttons |
| `scripts/systems/sandbox.gd` (`Sandbox`, node `GameWorld/Systems/Sandbox`) | The test kitchen |
| `scripts/ui/sandbox_panel.gd` (`SandboxPanel`) | The test kitchen's tools |
| `tests/teaching_test.gd` | Everything below, tested |

## When it runs

- **The guided first day** runs when the new-game screen's **Show me how**
  is ticked. It is ticked by default only for a profile that has never
  opened a restaurant and has never finished or skipped the guided day
  (`GuideMemory.should_offer_walk()`). The new-game screen passes
  `{"guide": true}` in the setup; `Tutorial.prepare(setup)` reads it.
- **Tips and the checklist** are on in every game started from the
  new-game screen (`{"teach": true}`) and in saves from before the guide
  existed. A world started any other way (tests, `--autostart`, the
  screenshot tool) has neither, so no existing suite or screenshot changes.
  The `guide`, `tipslog`, `checklist` and `kitchen_tools` scenarios of
  `tools/dev/shot_runner.gd` switch them on.
- **Skipping**: the pause menu's **I know this: skip the guide** (shown only
  while the guided day runs). Skipped or finished, it is never offered again
  unless the player ticks Show me how.

## How a step is defined

A step is a Dictionary in `GuideScript.walkthrough()` (or a tip's `steps`):

```gdscript
steps.push_back({"id": "wash", "topic": "cleaning",
	"text": "You only have so many plates. Put it in the sink with {grab}, then hold {use} to wash it.",
	"how": "the day's washed-dishes count went up",
	"enter": func(tt): tt.mem["n"] = tt.washed(),
	"target": func(tt): return tt.nearest(tt.fixtures("Sink")),
	"done": func(tt): return tt.washed() > int(tt.mem.get("n", 0))})
```

| Key | Meaning |
|---|---|
| `id` | Unique; the tips log's key. |
| `topic` | Tips log group: one of `GuideScript.TOPICS`. |
| `text` | One or two short sentences. Buttons are tokens: `{grab}` `{use}` `{alt}` `{dash}` `{move}` `{pause}`; never a key name. Names of things come from data (`Content.display_name`, a fixture's `display_name`). |
| `how` | How completion is detected, in words (this page's table). |
| `done` | `Callable(t: Tutorial) -> bool`. Checked five times a second once the step has been up for 0.8 s. |
| `target` | `Callable(t) -> Node / Vector3 / "tickets" / null`: where the marker goes. |
| `wait` | `Callable(t) -> String`: shown instead of `text` while the step can't be done yet ("" when it can). |
| `enter` | `Callable(t)`: runs when the step starts (`t.mem` is fresh scratch space). |
| `skip` | `Callable(t) -> bool`: checked after `enter`; true skips the step silently. |
| `when` | `Callable(t) -> bool`: the step stays hidden until it holds (the evening steps). |
| `read` | Seconds: a tip with no action (or whose action never comes) completes after this long. Walkthrough steps never use it. |

Write the text in the game's voice: short, warm, plain, no jargon, never
more than two lines on the card.

### How completion is detected

From what players actually did, never "press OK":

- **The interaction system's `acted` signal** (host): `Tutorial` keeps the
  `acted` events since the step began. `t.acted_on("Sink", GameConst.Verb.USE)`
  asks "did anyone use a fixture with that component", `t.saw_alt(true)` "did
  anyone toss", `t.picked_and_put_down()` "did one player pick something up
  with GRAB and put it down with GRAB".
- **The state of the world**: `t.someone_holds(pred)`, `t.dish_with(id)`,
  `t.dish_matching(recipe)`, `t.crate_newly_shelved()`, `t.crate_newly_cold()`,
  `t.count_food(id)`, `t.washed()`, the day's phase, the guide's guest's
  state, `t.served_since()`.
- A step's checks see every player, so **anyone in the crew finishes it**.
  The wrong action can't finish one: lifting a crate with GRAB is not "take
  one out" (that is a food item in hand), a tap on the OPEN sign is not a
  hold, a chilled crate in the fridge is not a crate on a shelf.

### Adding a step

1. Add a Dictionary to `GuideScript.walkthrough()` (or `_service_steps()`)
   where it belongs in the day. If it depends on the place or the menu,
   build it only when the data says so (see `market`, `grow`, `chop`,
   `drink`): never a check on the restaurant's id.
2. If it needs a new question about the world, add a small helper to
   `Tutorial` next to the others ("Looking at the world").
3. Add its row to the table below, and teach the scripted player in
   `tests/teaching_test.gd` (`do_step`) how to do it.

### Adding a tip

Add `{id, when: Callable(t) -> bool, steps: [...]}` to `GuideScript.tips()`.
It fires once per profile (`GuideMemory.mark_seen(id)`), the first time
`when` holds while nothing else is on the card and no menu is open. Keep it
to one to three steps; give each a `done` where there is an action to do, and
a `read` time.

## Holding the day

While the guided part runs, `DayManager.held` is true (`Tutorial._hold`):

- no prep countdown, no service clock (so no closing time), no scheduled
  guests, events or hazards (they all run off the clock);
- the rating can't move (`DayManager.rep_mult()` is 0);
- guests are `Tutorial.GUIDE_PATIENCE` (8×) as patient (stats source
  `guide`), so the first tables are forgiving.

It is released when the first `when` step comes up (after the first real
table) or when the guide is skipped. The service clock then starts from
the opening hour with every planned group still to come: a normal day one.
Rent is only ever charged at a day's end, which can't happen while held.

The guide's own first guest is one extra person of the restaurant type's
first guest type. While they wait to order, the menu holds only the dish
the player has just practised, so their first ticket is something they
know (`Tutorial._swap_menu_for_order`, restored the moment the order is
taken). The "real table" is the day's first planned group, called in early.

## Co-op and online

The host runs the script. The current step goes to every screen on the
shared `guide` channel (a snapshot channel, so a late joiner sees it).
Each screen draws the buttons of its own players' devices ("Space / A" when
two local players use different devices). "I know this" from a joining
player is the `guide_skip` request (the view carries the walkthrough's state,
`ws`, so a joiner's pause menu knows to offer it). Checked by
`tools/dev/gd.sh net net_teaching_test`: a late joiner sees the step with
its own buttons, finishes it by walking, and skips for everyone. The tips log is per player: each
screen records what it was shown.

## The checklist

`GuideChecklist.lines(world)` works out, each second, from the world:
chilled crates out of the fridge, a drink machine needing a refill, no
clean plates, out of an ingredient the menu needs (urgent: red); crates
still on the dock, nothing ordered for tomorrow, rent due tonight. At most
three lines, urgent first. Shown during prep and the evening; during
service only urgent lines; never at the results, behind a menu or in a test
kitchen. It sits on the left under the clock card and alerts, clear of the
ticket rail, and fades when a player walks behind it.

## The test kitchen

A separate mode on the new-game screen (**Test Kitchen**), for any place and
restaurant type. See `scripts/systems/sandbox.gd`'s header for how each
promise is kept. Tools (`SandboxPanel`, left of the screen; from the pause
menu, **Test kitchen tools** gives them the keyboard/gamepad focus):

- time: pause, 1x, 2x, 4x;
- **Send a test table**: a chosen guest type, ordering a chosen dish (they
  order the moment they sit) or "any dish" (you take the order);
- **Fill the tickets**: a table for every free table, all ordering at once;
- **Close doors** (the doors also close by themselves when the last test
  guest leaves), **Stock up** (a free crate of everything), **Save**,
  **Reset** (press twice);
- **Layout code**: **Copy** puts a short code (`MEC1.` + compressed text:
  the place, the type, the rooms built and every piece) in the box and on
  the clipboard; **Load** opens a fresh kitchen built from a pasted code.

It saves in its own slot (`kitchen`, not one of the three restaurant slots);
the new-game screen offers **Open my saved kitchen**. No rent, career,
milestones or medals.

## The first day, on one page

Steps in order. *Italic* steps only appear where the data calls for them.
The evening steps wait (hidden) until the evening.

| # | id | Says | Done when | Marker |
|---|---|---|---|---|
| 1 | `move` | Welcome to your kitchen! Walk around with {move}. | a player walks 2 m | – |
| 2 | `dash` | In a hurry? Tap {dash} to dash. | a player dashes | – |
| 3 | `pickup` | Press {grab} to pick something up, and {grab} again to put it down. | one player picks something up with GRAB, then puts it down with GRAB | nearest loose item or crate |
| 4 | *`market`* (train) | No truck comes to a train. Buy crates at the market stalls on the platform: {grab} a stall. | GRAB on a market stall | nearest stall |
| 4 | *`grow`* (station, if the menu has something to grow) | Nothing is delivered in orbit. Planters grow your vegetables: {grab} a ripe one to harvest it. (Waiting: "…this one is nearly ripe.") | a player harvests a planter (GRAB) | a ripe planter |
| 5 | *`printer`* (station) | The food printer makes the rest, for credits: {use} to choose, {grab} to take it. | a player uses the printer | the printer |
| 6 | `shelf` | Your stock is on the loading dock. Carry a crate to a shelf: {grab} to lift it, {grab} to set it down. (Waiting: "The delivery truck is on its way…") | a crate that wasn't on a shelf is on one | nearest crate on the floor |
| 7 | `fridge` | Chilled crates go bad if they stay out. Put one in the fridge. | a chilled crate that wasn't cold is in a fridge (skipped if none is out) | nearest warm chilled crate |
| 8 | `take_one` | Press {use} on a crate of *potatoes* to take one out. | a player holds the teaching ingredient | nearest crate of it |
| 9 | *`chop`* | Put the *potato* on a cutting board with {use}, then hold {use} to chop it. | one more chopped item exists | nearest cutting board |
| 10 | *`cook`* | Put it on the *fryer* with {grab}. Watch the ring: take it off with {grab} when it turns green. (Overdone: "That one went too far…") | a player holds it at its perfect stage | the cooker it is on |
| 11 | `plate` | Now plate it: hold the *fries* and press {grab} on the plate rack. | a clean plate holds it | the plate rack |
| 12 | *`assemble`* | Add the rest of the *garden salad*: *sliced tomato*. Hold the plate and {use} a crate to add straight onto it. | the whole dish is on a plate | a crate it still needs |
| 13 | *`drink`* (drink-heavy types) | Drinks: put a cup from the cup rack in the *coffee machine* with {grab}. Take it when it's full. | a player holds a perfect pour | the machine |
| 14 | `open` | Ready for your first guest? Hold {use} on the OPEN sign. | service has started | the OPEN sign |
| 15 | `order` | Your first guest is waving! Press {use} on their table to take the order. (Waiting: "…Wait for them to sit down and wave.") | the guide's guest has ordered | their table |
| 16 | `ticket` | Their order is now a ticket at the top of the screen. Make exactly what it shows. | a dish that satisfies their order exists | arrow at the ticket |
| 17 | `serve` | Carry it to their table and press {grab} to serve it. | an order was served | their table |
| 18 | `clear` | Clear the table: press {grab} on the dirty plate to pick it up. (Waiting: "Let them enjoy it…") | a player holds dirty dishes | the table |
| 19 | `wash` | You only have so many plates. Put it in the sink with {grab}, then hold {use} to wash it. | a dish was washed | the sink |
| 20 | `bin` | Burnt or spoiled food goes in the bin. Practise with a *potato*: hold {grab} at the bin. | something went in a bin | the bin |
| 21 | `real_table` | Here comes a real table. Look after them yourself: order, cook, serve, clear. | the day's first planned group has left | their table |
| – | | *The clock starts: "The clock is running: have a great first day!"* | | |
| 22 | *`supplies`* (truck) | Evening: the truck only brings what you order. {use} the manager's desk to order for tomorrow. | something is on tomorrow's order | the desk |
| 23 | `shop` | The manager's desk also sells equipment and teaches new dishes. Have a look: {use} the desk. | a player opened the catalog | the desk |
| 24 | `tomorrow` | That's everything! Hold {use} on the OPEN sign when you're ready for tomorrow. | the next morning has started | the OPEN sign |

The teaching dish (*italics* in the text) is chosen by
`GuideScript.teaching_chain()`: a dish on the starting menu, made from
something this restaurant buys in crates, preferring one that is chopped
and cooked, one ingredient, on a plate, with no optional extras. Diner and
bar: fries (potato → chop → fryer). Coffee shop: croissant (oven) and the
coffee machine. Pizza parlor: a salad (chop lettuce, add tomato), no cooker.

### First time tips

| id | When | Steps |
|---|---|---|
| `paper` | the first Morning Paper | Pick one story: each one changes today a little. (done when picked) |
| `upgrade` | the first evening with money for an upgrade | Find them in the Upgrades tab at the manager's desk. |
| `dish` | the first evening a dish can be learned | The Menu tab at the manager's desk has your cookbook. |
| `plans` | the first evening machine plans are affordable | the Workshop tab; arrows and turning with {alt}; the status lamp |
| `filter` | the first smart arm or sorter | Hold an item and press {use} on one to set its filter. |
| `rent` | the morning of the first rent day | Rent is due tonight, every 3 days. |
| `hazard_<place>` | the first hazard warning in each place | warnings come early with a countdown; upgrades soften them |
| `walkout` | the first table that walks out | what it cost; how to recover (the next day is gentler) |
| `coop` | a second player | toss with {alt} (done by tossing); ping with {alt} (done by pinging) |

The tips log (pause menu, **Tips & how to play**) shows everything the guide
has shown, grouped by topic, plus the how-a-day-works page
(`GuideScript.DAY_PAGE`).
