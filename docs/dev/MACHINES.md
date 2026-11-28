# Machines

How machine parts work, the rules they all keep, and how to build a new
one. Package A1 (Machines I) built the kit for moving, feeding and deciding;
package A2 (Machines II, "Making" below) the machines that put dishes
together; serving and dish return build on the same pieces.

## The rules

These are enforced in code (`scripts/fixtures/components/automation.gd`,
`machine.gd`) and checked by `tests/machines_test`.

1. **Machines only do what a player could do.** Handing something to a
   fixture uses the player's GRAB rules for its main slot (put down, pour a
   crate into a crate, put food on a plate), or the fixture's own
   `auto_insert` where it has one (racks, sinks, the dishwasher, the mixing
   bowl, drink machines). Taking something uses the same rules as a player
   picking it up: one unit out of a crate, one plate off a rack.
2. **Machines never create, destroy or duplicate an item.** If a hand-over
   fails, the item goes back where it was. Nothing is ever dropped on the
   floor or thrown away; machines don't feed bins. (Checked by running a
   messy 36-part layout for 60 s and counting every unit, crate and dish.)
3. **Machines never act through a wall.** Belts, arms, splitters and
   hoppers only reach cells with no wall in between (open doorways are
   fine). An **item hatch** lets items through a wall on purpose; people
   still can't walk or reach through it.
4. **Food that is still being made stays put.** Arms leave food on a cooker
   until it reaches its perfect stage, food on a chopper until it is cut, and
   a cup in a drink machine until it holds a full pour.
5. **Guests' tables stay off limits to machines.** No belt or arm puts
   anything on a guest's table or takes anything off one. Guests take their
   own dish off a **dining belt**; staff and players do the rest (see
   "Serving and returning").
6. **Every machine says what it is doing.** A lamp on its model and a
   plain-words line when you look at it. Each state has its own colour and
   its own bulb shape, so colour is never the only clue (with
   `Settings.colorblind_assist()` the bulbs are half as big again):

| Lamp | Shape | Means | Examples |
|---|---|---|---|
| green | ball | working | "Carrying tomato", "Moving fries (crispy)", "3 potatoes left" |
| blue (`Lamp.IDLE`) | flat disc | standing by: nothing wrong | "Waiting for something to carry", "Holding tomato: no ticket needs it", "No open tickets to make", "Waiting for a crate" (a hopper not set yet) |
| amber | cone | waited longer than it should, or a warning | "Waiting for a clean plate" (after 20 s), "Done: take classic burger" (after 20 s), "Running low: 2 tomatoes left", "Empty: swap in a fresh crate" |
| red | diamond | stopped: blocked, jammed or broken | "Nothing behind me", "Nothing in front of me", "A wall is in the way (fit an item hatch)", "The flat-top grill in front is full", "Jammed: hold USE to clear it", "No power" |

   A part that waits for something (`set_status(Lamp.WAIT, ...)`) shows
   blue until it has waited `Machine.late_after` (20 s) without a break,
   then amber; `set_status(..., true)` (an alert) is amber at once (a hopper
   running low or empty, a table ready to order on the Table Board, a
   dishwasher loaded by hand). A part queued behind a machine that is
   itself working or standing by (a belt waiting its turn, a hopper behind
   an order valve that is holding on purpose, a tub waiting for the
   freezer's to run out) is blue: only the part that is really late goes
   amber and only the part that is really stuck goes red. On the healthy
   Main Street line about 5% of lamp readings are green, 85% blue, 10%
   amber (empty spare hoppers) and none red (`autodiner_test`, `NUMBERS
   lamps`); before, two thirds were amber. `Lamp.IDLE` is 4 (added last,
   so saved lamps keep their numbers).

7. **Direction is always readable.** Arrows are painted on every part
   (belt surfaces and rails, arm base plates, chutes, splitter decks); a
   belt bends into a corner when it is fed only from one side; and while a
   part is carried or boxed in build mode its ghost shows floating arrows
   for where things come in and go out.

## Filters

Smart arms and sorters have a filter. It is set the same way everywhere:

- **USE while holding an item** copies that item's kind.
- **USE with empty hands** clears it (an empty filter means "anything" on a
  smart arm; on a sorter, everything turns off).
- A small tray above the part shows a picture of the filter.

A kind (`Automation.kind_key`) includes how the item is prepared, so
filters tell these apart:

| Item | Key |
|---|---|
| tomato / tomato slices | `tomato` / `tomato_sliced` |
| raw fries / fries cooked to stage 2 | `fries@0` / `fries@2` |
| spoiled tomato | `tomato~spoiled` (never matches a fresh filter) |
| crate of potatoes / empty crate | `crate:potato` / `crate:empty` |
| clean plate, cup, dirty dishes | `plate`, `mug`, `dirty` |
| a finished burger on a plate | `plate:burger` |

`Automation.kind_name(key)` gives the words ("Fries (crispy)"),
`with_article(key)` gives "a tomato", "crispy fries".

## The parts

| Part | Fixture id | Price | Plans | Plans price | Gate | Moves at |
|---|---|---|---|---|---|---|
| Conveyor Belt | `conveyor` | $70 | `bp_conveyor` | $40 | day 2 | `belt_speed`, 1.1 s a cell |
| Hopper | `hopper` | $90 | `bp_hopper` (belt) | $70 | day 2 | `arm_speed`, a unit every 1.4 s |
| Grabber Arm | `grabber` | $120 | `bp_grabber` (belt) | $90 | day 2 | `arm_speed`, 1.4 s |
| Buffer Shelf | `buffer_shelf` | $60 | `bp_buffer_shelf` (belt) | $100 | day 3, 1.5★ | `belt_speed`, 0.8 s |
| Auto-Chopper | `auto_chopper` | $260 | `bp_auto_chopper` (arm) | $160 | day 3, 1.5★ | `auto_chop_speed` |
| Splitter | `splitter` | $110 | `bp_splitter` (belt) | $150 | day 4, 2★ | `belt_speed`, 0.8 s |
| Long Arm | `long_arm` | $170 | `bp_long_arm` (arm) | $180 | day 5, 2.5★ | `arm_speed`, 1.4 s |
| Cold Hopper | `cold_hopper` | $180 | `bp_cold_hopper` (hopper) | $200 | day 4, 2★ | `arm_speed` |
| Belt Bridge | `belt_bridge` | $120 | `bp_belt_bridge` (splitter) | $260 | day 7, 3★ | `belt_speed`, 1.1 s |
| Smart Arm | `smart_arm` | $190 | `bp_smart_arm` (arm) | $240 | day 5, 2.5★ | `arm_speed`, 1.4 s |
| Sorter | `sorter` | $150 | `bp_sorter` (splitter + smart arm) | $320 | day 8, 3★ | `belt_speed`, 0.8 s |
| Item hatch | (in a wall) | $25 | needs `bp_conveyor` | | calm phases | |

The Workshop draws every plan on a branch (moving, feeding, deciding, making,
serving, place); prices, days and stars are in `docs/dev/UNLOCKS.md` and were
re-paced by U1 (a gate is the best rating ever reached).

What each does:

- **Belt** carries what sits on it to whatever it faces. Takes items from
  behind and from either side (feeding into a belt's side merges two lines),
  never from its front (two belts head to head would pass one item back and
  forth). Fed from one side only, its model bends into a corner.
- **Belt Bridge** two lanes: from behind, out of the front, underneath; from
  a side, straight across and out of the other side, over the top.
- **Grabber Arm** takes one thing from behind, puts it in front. Pulls one
  unit at a time out of crates. Won't pick anything up while nothing in front
  has room. **Long Arm**: the same, two cells each way, over whatever stands
  in between. **Smart Arm**: only picks up what its filter allows.
- **Splitter** takes from behind and shares between left, ahead and right
  in turn; a missing or full way is skipped, so with one way blocked
  everything goes the other.
- **Sorter** takes from behind; matches go straight on, the rest turn off
  to its right (its left if nothing is on the right).
- **Hopper** holds one crate and lets one unit at a time down its chute onto
  whatever is in front. Takes a fresh crate from a player (GRAB to swap; the
  empty one comes back to your hands), an arm or a belt (the empty one is
  stacked under the hopper, up to 4, for someone to take). A unit of the same
  food handed to it goes back into the crate. **Cold Hopper** keeps its crate
  chilled like a fridge, while it has power. A hopper **remembers what it
  holds** (`Hopper.holds`, saved as `h`): it learns from the first crate put
  in, or USE holding a crate (or one of the food) sets it; USE with empty
  hands forgets it, only while it is empty. Once set it takes no other
  crate ("is set to hold tomatoes"). A sign above it shows the food and the
  units left, white, amber while running low (a quarter of a crate, at
  least 2), red at none; the lamp is amber at once while low or empty. The
  Stocker keeps it topped up (see "Closing the loop").
- **Buffer Shelf** holds four things, first in first out, and lets them out
  of its front; takes from behind or the sides. Players GRAB the oldest.
- **Auto-Chopper** chops what lands on it and drops the result onto a line
  part in front (belt, bridge, splitter, sorter, buffer, hopper). With a
  plain counter in front it keeps the food for someone to take.
- **Item hatch**: GRAB with empty hands at a wall handle in build mode (a
  calm phase) fits one for $25, or takes it out again.

## How the stations take part

| Station | Takes from machines | Gives to machines |
|---|---|---|
| Grill, fryer, oven (`Cooker`) | its slot's normal rules | only at the perfect stage or later (`auto_keeps`) |
| Cutting board, auto-chopper (`Processor`) | its slot (choppable food) | only once cut (`auto_keeps`) |
| Drink machines (`CoffeeBrewer`) | clean cups; a refill (beans, syrup, keg) loads it (`auto_insert`) | only a cup with a full pour (`auto_keeps`) |
| Mixing bowl (`Mixer`) | ingredients that fit a batch (`auto_insert`), never into its tray spot (`auto_refuse`) | the finished tray |
| Plate and cup racks (`DishRack`) | clean dishes (`auto_insert`) | one clean dish (`auto_extract`, `auto_peek`) |
| Sink, dishwasher | dirty dishes (`auto_insert`) | |

## Building on it (for the next machines)

**A machine part** is a fixture scene in `scenes/automation/` with a
component that extends `Machine` (`scripts/fixtures/components/machine.gd`):

```gdscript
class_name Assembler
extends Machine

func _ready() -> void:
	super._ready()
	takes_input = true          # handles hand-overs itself

func machine_tick(delta: float) -> void:   # host only, from the registry
	if not check_working():                # power / broken / jammed: red
		return
	...
	if pass_slot(slot, fixture.front_dir()):    # hand on, or show why not (red)
		set_status(Lamp.GO, "Plated a burger")
	...
	set_status(Lamp.WAIT, "Waiting for %s" % Automation.with_article(key))

func machine_insert(it: Item, from: Vector2i) -> bool: ...   # something handed to it
func refuse_reason(it: Item, from: Vector2i) -> String: ...  # "is full" (after "The assembler in front")
func has_room(from: Vector2i) -> bool: ...                   # arms ask before picking up
func machine_extract(to: Vector2i) -> Item: ...              # an arm takes from it
func machine_peek() -> String: ...                           # kind key of what it would give
func output_cells() -> Array[Vector2i]: ...                  # for belts drawing corners
func carries() -> bool: ...                                  # happy to be handed things?
```

What `Machine` gives you:

- **Registry.** `on_placed` joins `world.machines` (a `MachineRegistry`
  under `GameWorld/Systems/Machines`), `on_lifted` / leaving the tree
  leaves it. The registry ticks `machine_tick(delta)` on the host in net-id
  order; `server_tick` does nothing for machines. Tests can call
  `world.machines.tick(dt)` to run a layout faster than real time.
- **Neighbours.** `neighbour(dir, steps)` and `look(dir, steps)` (with
  `"wall"`) are cached until `world.machines.epoch` changes (any fixture
  placed, lifted or removed, any wall or hatch change). `world_dir(local)`
  turns a local direction ((0,1) front, (1,0) left) into a world one.
- **Hand-overs.** `hand_to(dir, item, steps, where)` and `pass_slot(slot,
  dir, ...)` offer an item and set a red status with the reason when it is
  refused. `missing_text()` gives "Nothing in front of me" / "A wall is in
  the way (fit an item hatch)".
- **Status.** `set_status(Lamp.GO|WAIT|STOP|OFF, text)`: the lamp on the
  model changes colour and `status_text()` returns the words; both are
  replicated and saved (keys `l`, `w`). Put the lamp with the `lamp_pos`
  export.
- **Filter.** Set `uses_filter = true` (and `filter_pos`) and you get the
  USE-to-set / USE-to-clear behaviour, the picture, `passes(key)` and the
  saved `filter` (key `f`).

**A station that takes part without being a machine** implements any of
`auto_insert(it)`, `auto_refuse(it) -> String`, `auto_extract()`,
`auto_keeps(it)`, `auto_peek()` on its component. A station that should
also show a lamp or push its work onto belts can add a small `Machine`
with `takes_input = false` (see `AutoOutput` on the auto-chopper).

**The calls everything uses** (`Automation`): `try_insert(f, it, from)`,
`try_extract(f, to, filter)`, `peek_key(f)`, `has_room(f, from)`,
`refusal(f, it, where, from)`, `items_pass(world, a, b)`, `reach(world,
from, dir, steps)`, `kind_key / kind_name / with_article / kind_model`.

**Models** go in `scripts/art/models_machines.gd` (`ModelsMachines`), which
has the shared pieces: `flat_arrow`, `chevron`, `hazard`, legs, the lamp and
the filter tray. Give each part a whole-part model key (`part_<id>`) for its
catalog icon and ghost (`"model"` in the fixture's seed options), and add a
line to `MachineRegistry.GHOST` for its ghost arrows.

**Content** goes in a seed module (`tools/dev/seed/72_machines.gd` holds
these parts and their plans); run `tools/dev/gd.sh seed`.

**Hatches** are part of the layout (`RestaurantGrid.hatches`, saved and
replicated with it; `set_hatch`, `has_hatch`). `BuildManager.toggle_hatch(a,
b)` and `can_fit_hatch(a, b)` build them; the registry draws them.

## Making (Machines II)

Package A2 added the machines that put a dish together, the attachments
that do a step that used to need hands, and two parts that only exist in
each place. A line stops at "a finished, correct dish sits on a belt or a
counter"; serving it and bringing plates back belong to the serving package.

### The parts

| Part | Fixture id | Price | Plans | Plans price | Gate | Speed |
|---|---|---|---|---|---|---|
| Plate Dispenser, Cup Dispenser | `plate_dispenser`, `cup_dispenser` | $140 each | `bp_dish_dispenser` (hopper) | $140 | day 5, 2★ | `arm_speed`, a dish every 1.2 s |
| Auto-Stirrer | `auto_stirrer` | $150 | `bp_auto_stirrer` (arm) | $120 | day 4, 2★ | holds a pot at a simmer |
| Scoop Arm | `scoop_arm` | $200 | `bp_scoop_arm` (arm) | $160 | day 4, 2★ | `arm_speed`, a scoop every 2.6 s |
| Assembler | `assembler` | $380 | `bp_assembler` (arm + dispensers) | $420 | day 8, 2.5★ | `arm_speed`, 0.6 s a layer |
| Order Valve | `order_valve` | $220 | `bp_order_valve` (assembler + sorter) | $480 | day 12, 3.5★ | `belt_speed`, 0.8 s |
| Ticket Assembler | `ticket_assembler` | $650 | `bp_ticket_assembler` (assembler + valve) | $1,200 | day 14, 4★ | as the assembler |
| Clockwork Arm (Main Street) | `clockwork_arm` | $150 | `bp_clockwork_arm` (arm) | $200 | day 6, 2.5★ | 2.1 s, no power |
| Cellar Chute (Main Street) | `cellar_chute` | $160 | `bp_cellar_chute` (hopper) | $320 | day 9, 3★ | 3 s + 0.12 s a cell |
| Overhead Rail (train) | `overhead_rail` | $110 | `bp_overhead_rail` (belt) | $220 | day 6, 2.5★ | `belt_speed`, 1.1 s |
| Ice-Box Larder (train) | `larder_hopper` | $240 | `bp_larder_hopper` (hopper) | $320 | day 9, 3★ | `arm_speed`, 1.4 s |
| Pneumatic Tube (station) | `pneumatic_tube` | $180 | `bp_pneumatic_tube` (belt) | $260 | day 6, 2.5★ | 0.5 s + 0.03 s a cell |
| Tractor Pad (station) | `tractor_pad` | $170 | `bp_tractor_pad` (arm) | $280 | day 9, 3★ | pulls within 2.6 m |

Star gates compare with the best rating the restaurant has ever reached
(`Career.stars_reached()`), so a bad day never takes plans away
(`BuildManager.blueprint_lock_reason`). Content:
`tools/dev/seed/74_machines_making.gd`.

- **Plate / Cup Dispenser** (`DishDispenser`) holds up to 12 clean dishes of
  one kind. It looks along the line in front (belts, an arm's reach) to the
  machine at the end and hands out a dish only when that machine wants one
  and none is already on its way: an assembler ready for a new dish, an empty
  counter, a drink machine with its cup spot free, a station with something
  ready to serve. It is filled like a rack (GRAB a pile; a belt or arm brings
  them), and it pulls single plates from a rack standing behind it when it
  runs low, so the racks work as a dispenser's store.
- **Assembler** builds one chosen dish again and again. USE holding a
  finished example copies that exact dish, extras included; USE with empty
  hands clears it. It takes a container and ingredients from behind and the
  sides (never its front), waits them on a six-spot tray, lays them on in the
  right order, and puts the dish out of its front onto a belt, a counter or
  into a station. It takes ingredients for the dish it is building and the
  next one, so one belt carrying two kinds of thing doesn't jam (three or
  more kinds can: see "A restaurant that runs itself"). While a finished
  dish waits in its out spot (nothing in front, or the counter in front
  full) it builds the next one, which then waits on its work spot. Food
  that melts (ice cream) is only wanted once the rest of the dish is in, so
  a scoop never melts on the tray waiting for the fudge. A board
  above it shows the dish, and the shelf under the board shows what it is
  still waiting for. Refusals read like "The assembler in front won't plate
  beef patty that isn't done yet (rare)", "... doesn't need chopped lettuce",
  "... already has enough burger bun and is waiting for chopped lettuce",
  "... needs a plate". GRAB with empty
  hands takes out the finished dish, then anything spoiled or unwanted on the
  tray, then the dish being built.
- **Ticket Assembler** is an assembler that reads the open tickets (below)
  instead of being set.
- **Order Valve** holds what comes down a line and lets it through only
  while open tickets need it and the line ahead isn't already holding enough
  of it: "Holding tomato: no ticket needs it", "Holding tomato: 1 wanted, 1
  already on the way", "Letting tomato through (2 wanted)". A raw thing counts
  once for every part of a dish it goes into (a tomato for tomato slices,
  batter for a waffle, flour and an egg for a muffin). "On the way" is every
  unit of it, or of what it becomes, on the line ahead: each belt, arm,
  station and assembler the line reaches, following arms that take from a
  station (up to 24 parts); a finished dish isn't counted (it already covers
  its ticket). When the line ends at an assembler it also lets through no
  more than that assembler will take now, so nothing waits at the
  assembler's door blocking the belt for everything else. It holds one thing
  at a time: give each kind its own valve. Waiting for a busy station in
  front (a patty still on the grill) is amber, not red.
- **Auto-Stirrer**, **Scoop Arm** and the self-running appliances: see the
  table below.
- **Clockwork Arm** (Main Street) is a grabber that needs no power, so it
  keeps moving through the street's power dips; a little slower (2.1 s).
- **Cellar Chute** (Main Street) and **Pneumatic Tube** (Orbital Galley)
  are linked ends (`LinkedPort`): something handed to an end (from behind or
  a side) goes to the nearest other end of the same part with the same
  coloured band and comes out of that end's front. USE with empty hands
  changes the band (red, blue, green, yellow); ends work both ways. The chute
  takes only crates, sacks and cartons, slowly and without power (loading
  dock to kitchen hoppers, through the storeroom wall); the tube takes
  anything but a crate, fast, with power, anywhere on the station. These are
  the one way besides a hatch that things cross a wall: the link is built
  into the walls and floor.
- **Overhead Rail** (Dining Car Express) is a belt hung from the roof at
  1.95 m: it carries like a belt and hands down onto whatever stands in
  front, and its cell stays walkable, so a line crosses the narrow galley's
  aisle without closing it. It doesn't bend into corners.
- **Ice-Box Larder** (Dining Car Express) is a chilled hopper for three
  crates of the same food, fed oldest first: stock bought at a stop waits
  cold in one cell until the next station.
- **Tractor Pad** (Orbital Galley) is a walk-over floor plate that pulls
  loose things within 2.6 m in the same room onto itself and hands them on;
  it gathers up what a gravity hiccup scatters. Never rubbish or boxed
  equipment.

### The rules for making a dish (`MakingRules`)

- **Nothing raw, burnt or spoiled goes on a dish.** Cooked food must have
  reached its perfect stage and not be burnt (quality above 0). The one
  exception is food cooked whole on its dish after assembly: an oven item the
  oven only takes on a plate (pizza dough, no `ovenable` tag) goes on raw,
  and the assembler hands the dish on to an oven line.
- **Layered dishes** (club sandwich, parfait) go on in their order; anything
  arriving early waits on the tray.
- **"After" items** (anything tagged `drink`: coffee, soda, beer) are poured
  by a drink machine once the rest is in. The assembler builds the rest and
  hands the dish on: a latte assembler puts milk in a cup and passes it to the
  coffee machine in front. **"Before" items** (portions a station serves onto
  a dish: soup, hot chocolate, shakes, smoothies, slices off the dessert
  stand) must already be on the dish it is given (a plate with a slice of pie
  for "apple pie with ice cream"). A baked **batch** that no station serves
  (a tray of muffins) can be given to the assembler, which takes one portion
  per dish.
- **Melting** food (ice cream) goes on last, just before the dish leaves.

### The ticket assembler and double-booking

A ticket assembler claims one open ticket at a time and builds exactly that
order, extras included. The rule against double-booking
(`MakingRules.uncovered`), as far as machines can know:

1. A ticket is **covered** when a dish in the kitchen will already satisfy
   it: on a counter or a belt, in someone's hands, in an assembler's out
   spot, or on its way to its last step (a cup of milk heading for the coffee
   machine covers a latte). Each such dish covers one ticket, the oldest that
   asks for it. Dishes already with guests don't count. A plate a player is
   still building by hand can't be known about and is not counted.
2. A ticket **claimed** by another ticket assembler is taken.
3. A ticket assembler takes the **oldest** uncovered, unclaimed ticket it
   can work on (it has something to add, and no station portion is missing).
   One exception keeps a kitchen moving: if everything for a younger ticket
   is already on its tray and the oldest one's food isn't, the younger one
   goes ahead.
4. It lets go of its claim the moment the dish is made (the dish then covers
   the ticket), or when the ticket goes away (served by hand, guests left).
   A half-built dish whose ticket went away is held until another ticket
   wants it, or a player takes it out (GRAB).
5. It gathers ingredients for its ticket and the next uncovered ones (at
   most three) as far as its six-spot tray can hold them beside what the
   claimed dish still needs, counting what is already on the tray. With no
   tickets it takes nothing and builds nothing ("has no open ticket that
   needs it"). While it has a ticket it also takes one stray thing at a
   time that a dish on today's menu uses, if the tray has room to spare
   beyond the claimed dish: food let through for a ticket that has since
   gone (guests who gave up on dessert) waits on the tray for the next
   ticket instead of blocking its belt for good.

The order valve counts the same way but ignores claims (a claimed dish isn't
made yet, and the valve is what feeds it).

### Every dish by machine

What a full line looks like for each dish, and which step used to need
hands. "Dispenser" is a plate or cup dispenser; "hopper" can be a cold
hopper or (train) the ice-box larder; an assembler's inputs are belts or arms
into its back or sides.

| Dish | A full line | Hands-only step, and how it is automated |
|---|---|---|
| Classic Burger | buns and plates: hopper, dispenser, one belt into the assembler; patties: cold hopper onto a grill, arm into the assembler; lettuce or tomato: hopper, auto-chopper, belt into the assembler | none |
| Crispy Fries | potatoes: hopper, auto-chopper, belt, fryer, smart arm (crispy) into an assembler; dispenser into the assembler | none |
| Garden Salad | lettuce and tomatoes: hoppers, auto-choppers, belts into an assembler; dispenser into the assembler | none |
| Coffee | beans: hopper, belt into the coffee machine; cup dispenser into the machine; arm out | pouring to full: the machine keeps the cup until the pour is right (A1) |
| Tomato Soup | tomatoes and milk: hoppers, belt into the soup pot; dispenser into the pot; auto-stirrer facing the pot; arm out | stirring: the **Auto-Stirrer** holds it at a simmer (costs a cell and power; can't save a pot that has boiled over) |
| Club Sandwich | bread: hopper, toaster, arm into the assembler; cheese, tomato slices, chopped lettuce on any belts into it (layers wait on the tray) | popping the toaster: it pops itself golden, and now refuses more bread while popped toast waits, so toast is never pushed back down to burn |
| Waffles (+ syrup) | batter: cold hopper, belt, waffle iron, arm into an assembler; syrup: hopper into it; dispenser into it | flipping: a machine-fed iron flips itself, 2.5 s late (by hand is faster) |
| Ice Cream Sundae | tubs: cold hopper, belt into the freezer; **scoop arm** (freezer behind it) into an assembler; fudge: hopper into it; dispenser into it | scooping: the **Scoop Arm**, 2.6 s a scoop, only when the machine in front wants one |
| Apple Pie (+ ice cream) | shells and sliced apples on one belt to a counter (the shell fills there); smart arm set to an unbaked pie into the oven; arm into a dessert stand; dispenser into the stand; arm out (into an assembler with a scoop arm for the ice cream) | cutting: the stand cuts a pie a machine delivers, slowly (C1) |
| Milkshake | scoop arm into the blender; milk: hopper into it; cup dispenser into it; arm out | holding the lid: a machine-fed blender runs on low with the lid clamped (C1); scooping: Scoop Arm |
| Latte | milk: cold hopper into an assembler; cup dispenser into it; the coffee machine in front of it; arm out | none (the assembler builds up to the pour) |
| Croissant (+ jam) | raw croissants: hopper, belt, oven, arm into an assembler; jam: hopper into it; dispenser into it | none |
| Muffin | flour and eggs: hoppers, belt into the mixing bowl; arm into the oven; arm into an assembler (it takes the whole tray, one muffin per plate); dispenser into it | whisking: a machine-fed **mixing bowl whisks by itself** at 0.4 times hand speed; taking muffins off the tray: the **assembler** serves portions from a baked tray |
| Hot Chocolate | milk and cocoa: hoppers into the milk pan; auto-stirrer; cup dispenser into the pan; arm out | stirring: Auto-Stirrer |
| Berry Smoothie | bananas, berries, yogurt: hoppers into the blender; cup dispenser into it; arm out | holding the lid (C1) |
| Toasted Bagel | bagels: hopper, toaster, arm into an assembler; cream cheese: cold hopper into it; dispenser into it | popping (as the club sandwich) |
| Yogurt Parfait | yogurt, berries, granola: hoppers onto any belts into an assembler (it layers them in order); cup dispenser into it | layering in order: the assembler's tray |
| Cheesecake (+ berries) | biscuits, cream cheese, eggs: hoppers into the mixing bowl (it whisks itself); arm into the oven; arm into a dessert stand; dispenser into the stand; arm out (into an assembler for berries) | whisking: self-whisking bowl; cutting (C1) |
| Affogato | tubs into the freezer; cup dispenser into the freezer (it scoops into a parked cup); arm into the coffee machine; arm out | scooping: the freezer scoops for a parked cup (C1) |
| Pizza (Pizza Parlor) | dough: hopper into an assembler; sauce, cheese, toppings into it; dispenser into it; belt from its front into the oven; arm out | baking whole: the assembler builds it raw and hands it on to the oven line |
| Soda, Beer (Pizza Parlor, Bar) | syrup or kegs: hopper, belt into the fountain or tap; cup dispenser into it; arm out | pouring to full (A1) |
| Chicken Wings (+ dip) | wings: cold hopper, belt, fryer, smart arm (crispy) into an assembler; dip: hopper into it; dispenser into it | none |

`tests/making_test` runs one machine-made dish of every course for the Diner
(burger, soup, sundae, coffee) and the Coffee Shop (muffin, parfait,
affogato, latte) from crates to a counter, plus the club sandwich, a pizza
and the three-ticket run.

### Hooks into the appliances

The appliances keep their hand play; these were added for machines
(`# hook: A2`): `SimmerPot.machine_stir`, `IceCreamFreezer.auto_scoop` and
`auto_unscoop`, `Mixer.machine_fed` with its own slow whisk,
`Toaster.auto_peek` (arms couldn't see popped toast) and its refusal while
popped toast waits, `WaffleIron.auto_peek`.

## Saves

Machine state is saved with each fixture: lamp and status (`l`, `w`), filter
(`f`), what a hopper holds (`h`), a belt's jam (`j`) and entry side (`e`), a splitter's next output
(`n`), a bridge's crossing direction (`h`); Machines II adds an assembler's
dish (`j`), a ticket assembler's claim (`c`, `cc`), a valve's gate (`o`), a
dispenser's count (`n`), a linked end's band (`ch`), a stirrer's paddle
(`s`) and a mixing bowl's self-whisk (`m`). Every key is optional, so saves
from before Machines I (belt, arm and auto-chopper with only `{"j": true}`)
load and run. A layout without `hatches` has none.

## Serving and returning

Package A3 (Machines III): everything after "a finished dish exists". The
code is in `scripts/fixtures/components/` (`serving.gd` holds the shared
rules), the staff side in `scripts/ai/staff_brain.gd`, and it is checked by
`tests/serving_test` and `tests/net_serving_test`.

| Part | Fixture id | Price | Plans | Plans price | Gate |
|---|---|---|---|---|---|
| Table Board | `status_board` | $45 | `bp_status_board` | $30 | day 2 |
| Dish Drop | `dish_drop` | $110 | `bp_dish_drop` (belt) | $130 | day 3, 1.5★ |
| Heated Pass | `heated_pass` | $140 | `bp_heated_pass` (belt) | $180 | day 4, 2★ |
| Order Pad | fitted to a table | $40 a table | `bp_order_pad` (board) | $220 | day 5, 2.5★ |
| Dining Belt | `dining_belt` | $95 | `bp_dining_belt` (pass + splitter) | $500 | day 10, 3.5★ |

The dishwasher, sink, racks and bin needed no new parts: they gained the
machine rules below.

**Order pads.** USE with empty hands on an empty table before opening (or in
the evening) fits a pad for $40; USE again takes it off. A table with a pad
orders by itself `CustomerGroup.PAD_DELAY` (8 s) after it is ready, dessert
round included; the tickets look like any others. (Taking a pad off gives
the $40 back, so one fitted by mistake costs nothing.) The trade-off: a person
who gets there first takes the order at once, and dishes ordered on a pad
tip `PAD_TIP` (70%) of a hand-taken order. The pad's screen glows amber
while the table is ordering on it, and the table says "Ordering on the pad".

**The dining belt** is a belt (it chains, merges and bends like one) for the
dining room. A seated guest takes a dish off it themselves when:

- it is **exactly** their order (same extras) and still eatable: a guest
  never takes the wrong dish, a different burger or a burnt one;
- the belt cell touches their chair or their table (no wall between);
- they have room in front of them. In the dessert round their empty plate
  goes onto their empty cup, or else onto the belt in the dessert's place
  (it then turns off at the next parking spot, below).

**Who gets it.** Of everyone who can reach the dish, the guest who has
waited longest gets it (orders are stamped when taken: `order["at"]`). A dish
passes a newer order by if an older one sits further along the line, unless
it has been stuck on one cell for `GIVE_AFTER` (3 s). Two guests at the same
cell: the one who ordered first.

**Dishes nobody wants** ride on: round and round on a loop, or to the end
of a line, where they wait (amber: "Nobody here ordered fries: take it
off"). After `PARK_AFTER` (40 s) with nobody along the line wanting it, a
dish turns off onto the first part beside the line that takes it (a buffer
shelf, a dish drop, a plain belt back to the kitchen). Dirty and empty dishes
turn off straight away. With nowhere to park, the Waiter takes such a dish
off and puts it back on a pass (a dirty one goes to the dish drop), or a
player does. Nothing is ever thrown away by a machine. Food on a belt melts
and spoils as it would anywhere. Dishes queued behind another on a dining
belt show amber ("Queued behind another dish"), not red: that is normal.

**Belts and guest paths.** Every machine part in a dining room blocks
walking like furniture. A part may not go where it would cut any table off
from the front door, or on the door's own cell; build mode says why ("That
would cut the red table off from the door") on the ghost's hint and when you
try. Guests already seated can always leave: the rule keeps their way out.

**The Heated Pass** holds four finished dishes (nothing else) put on it from
behind or the sides, by belts, arms or people. Nothing on it melts for its
first `HeatedPass.HOLD` (45 s): its chilled tray keeps desserts under the
heat lamps. It never pushes dishes out: a waiter, a player or an arm takes
them. GRAB with empty hands gives the dish for the guest who has waited
longest; an arm takes the oldest. Its line says what's next and for whom.
(Hot food doesn't cool in this game, so "warm" is the look; melting is the
real clock.)

**The Waiter** now: takes orders, carries finished dishes from a Heated Pass
or a Pass Counter to the table that ordered them (the longest-waiting guest
first, exact orders before near ones), and buses tables in between. A dish
nobody wants any more goes back on a pass. With `staff_speed` (Staff
Training) every member of staff walks and works faster.

**Staff never race a player.** A task marked to yield (taking an order,
picking up from the pass, serving) is given up when a player is closer to
it and heading there (walking toward it, standing at it, or with it
highlighted); the waiter says "Letting you take it" and picks something
else. Two staff never go for the same order.

**Dish return.**

- The **Dish Drop** takes dirty dishes from the Busser, the Waiter, a player,
  a belt or an arm (up to 20) and sends them out of its front in stacks of
  at most `STACK` (4) onto a belt, into the dishwasher or into a sink. Piles
  never topple on machines: a stack rides as one item, and small stacks fit
  the washer.
- The **dishwasher** takes dirty dishes from machines. Loaded by a machine it
  starts by itself once nothing new has come in for `AUTO_START` (5 s);
  loaded by hand it waits for USE, as before. When clean it hands them on:
  to an arm (`auto_extract`), or onto a line part in front of it
  (`WasherOutput`, which also gives it a lamp), plates and cups in separate
  stacks so each goes to its own rack. The Dish Hand leaves a dishwasher
  that has a belt in front alone.
- A **sink** can be loaded by a belt or arm, but scrubbing still takes hands
  (a player or the Dish Hand); an arm can lift clean dishes off its drain
  board.
- **Racks** take clean stacks from machines (a stack of the wrong kind waits:
  "The plate rack in front only takes plates"; a sorter set to cups splits
  them).
- **Bins** refuse every machine ("is for people: machines never throw things
  away"). Rubbish goes in only when a person decides.

**The Table Board** shows a tile per table in the tables' colours: amber
(blinking) ready to order, teal ordering on its pad, cream with a dot per
dish it is waiting for and a patience bar, green eating, brown needs
clearing, pale blue reading the menu. It rings when a table is ready to
order and its line names who is waiting for what.

**Online.** All of it runs on the host. Clients see guests taking dishes
(item locations), pad orders as tickets, the pad flag and board tiles in the
fixture state, and the waiter's job in the worker's state (`t`).

**Saves.** New keys, all optional: a table's pad (`p`), a dish drop's
counts (`p`, `m`), a dishwasher's self-start timer (`f`), the board's tiles
(`b`). A dish's time on a dining belt is not saved (it starts again).

## A restaurant that runs itself

Package X1 ran the three halves (moving, making, serving) together for the
first time, in every place, and fixed what broke. `tests/autodiner_test`
builds each restaurant from the live floor plan (`tests/
autodiner_layout.gd`), opens the doors and lets guests walk in off the
street; after that nobody touches anything. `tests/net_autodiner_test`
shows the same diner to a joining client. `tools/dev/gd.sh shot out.png
--scenario=autodiner --expand=kitchen_extension,kitchen_extension_2,corner_kitchen
--delay=5` takes its picture.

What the suite proves, each with every ticket made exactly and taken by
the guest who ordered it, nobody walking out, no dish or unit of food made
or lost, every plate and cup back in its dispenser, the day's money up and
no machine left on red:

- **Main Street diner, a whole service** (11 groups, about 23 burgers with
  and without lettuce and tomato): pads, a ticket assembler fed through
  order valves from crates, the grill and two auto-choppers, a plate
  dispenser, a dining belt, the busser, dish drop, dishwasher, back to the
  dispenser.
- **A dessert round**: everybody orders a sundae on the pad after their
  burger; the scoop arm and a fudge valve feed the same assembler.
- **A partly automated kitchen**: the same line ends on a heated pass; a
  player takes every order by hand and now and then carries a dish off the
  pass; the waiter carries the rest and never goes for a dish the player
  took.
- **Coffee shop on the Dining Car Express**: coffee and croissants (with or
  without jam). The line out crosses the galley's aisle on an **overhead
  rail**; croissants wait chilled in an **ice-box larder**; a valve gives
  the coffee machine a cup only for a coffee ticket; a sorter splits cups
  from plates on the way back.
- **Bar on the Orbital Galley**: beer and wings. The galley and lounge don't
  touch, so two **pneumatic tubes** on different bands carry the food and
  the beer to the dining belt; a **tractor pad** gathers a plate a gravity
  hiccup knocks to the floor into the dish drop. Dip is crossed off the menu
  board (the line has no way to add it).

### The worked layout: Main Street burgers

The hatch is in the wall between the kitchen and the dining room, between
the two swing doors. One character a cell; the dining room on the left, the
kitchen on the right, `|` wall, `/` doorway, `]` the item hatch.

```
     dining room   kitchen
     012345678 |  9.......16
  0  #...#...# |  ......#.
  1  ......... |  ..C.....
  2  ......... |  .GvC...#
  3  .t..t.... /  .avH....
  4  .~~~~~~~~ ]  =T===vH.
  5  .t..t..t. |  .sPKK.b.
  6  ......... /  .F=vvC..
  7  ......... |  .CWHC..#
  8  #..#.#... |  ..Db...#
```

`T` ticket assembler, facing the hatch. `=` belt and `~` dining belt, both
running left. `v` order valve, `H` hopper, `C` cold hopper, `b` a buffer
shelf of spare crates topping up the hopper beside it. `G` grill, `a` arm,
`K` auto-chopper (tomato, lettuce), `s` scoop arm with `F` the ice cream
freezer behind it (`C` below it holds spare tubs), `P` plate dispenser,
`W` dishwasher, `D` dish drop. `t` a table with an order pad. `#` what was
already there (plants, the menu board, the sign, the register, fridges,
the extinguisher and mop).

Why it is laid out that way:

1. Every ingredient comes through its own order valve, so the line only
   makes what tickets ask for and lets nothing onto the shared feed belt
   that the assembler won't take straight away; that is what keeps a belt
   carrying buns, lettuce, tomato, fudge and plates from jamming.
2. Cooked and melting food never waits on a shared belt: the patty arm and
   the scoop arm reach straight into the assembler's two sides, so a patty
   can't burn on the grill behind a queue and a scoop can't melt.
3. The plate dispenser feeds the last cell of the feed belt and only hands
   out a plate when the assembler is ready for one, and the way back (dish
   drop, dishwasher, belt) ends in that same dispenser, so the twelve
   plates go round and round without anyone carrying them.
4. The tables sit on both sides of the dining belt, one table every third
   cell, so every guest reaches the belt across their own table, and the
   belt stops a cell short of the far wall so guests can walk round it.
5. The doorways, the cell by the dish drop and a corridor along the far
   wall stay clear, so the busser, a new hire from the loading dock, and a
   player bringing fresh crates can reach the dining room, the dish drop and
   every hopper.

### The two gaps the making package reported

- **An assembler won't take a new plate until its finished dish has been
  taken.** A bug, fixed: while a finished dish waits in its out spot
  (nothing in front, or the counter in front full) the assembler takes the
  next plate and builds the next dish, which waits on its work spot; the
  lamp keeps saying "Done: take classic burger" (amber).
- **One belt carrying three or more kinds into one assembler can jam.**
  Both. With a *plain* assembler it is puzzle friction: it takes enough for
  two dishes, so a third bun at its door blocks the lettuce behind it. The
  belt now says exactly why, in red: "The assembler in front already has
  enough burger bun and is waiting for chopped lettuce". The fix a player
  makes: give each kind its own way in (behind and both sides; an arm or a
  long arm into a side), or use a ticket assembler with an order valve on
  each kind's line. With a *ticket* assembler and valves it was a bug, now
  fixed: the valves let through more than the assembler could hold (it
  gathered for at most four tickets, the valves for all of them), and later
  tickets' food filled its tray while the claimed burger's last item waited
  behind it. The assembler now gathers ahead only as far as its tray holds,
  the valves let through no more than it will take, and a stray left over
  from a ticket that went away waits on its tray instead of blocking the
  belt. One valve still holds one thing at a time, so two kinds through one
  valve wait behind each other: one kind per valve.

### What else running the whole chain fixed

- The order valve counted a finished dish twice (it covers its ticket and
  was counted again as on the way), so the line ran only a dish or two ahead
  of the guests. Eight queued tickets: 78 s before, 49 s after.
- A crate poured into a hopper to its last unit stayed, empty, on the shelf
  or belt it came from and blocked it; it is now stacked under the hopper.
- The busser stood idle all service retrying a chair it couldn't walk to
  (boxed in by a belt and a plant pot); staff now skip sides nobody can
  reach.
- Ice cream was scooped while the fudge was still on its way and melted on
  the tray; it is now scooped once the rest of the sundae is in.
- What is inside a pneumatic tube or cellar chute was hidden only on the
  host; clients saw it sitting in the tube. Now timed on every screen.
- Lamps: a hopper behind a valve holding on purpose, a tub waiting for the
  freezer's to run out and a bag of beans waiting for room in the coffee
  machine read amber, not red.

### Throughput

The Main Street line above, sixteen burgers (all four kinds) queued at once,
each taken off the end of the dining belt as it arrives; measured by
`autodiner_test` (`NUMBERS` lines):

| Setup | Burgers a minute, once running | First burger after |
|---|---|---|
| Base speeds | 12.8 | 17 s |
| Belt Gearbox and Servo Motors maxed (`belt_speed` x1.75, `arm_speed` x1.6) | 12.9 | 12 s |
| ... and Hot Burners and Hardened Blades maxed (`cook_speed` x1.36, `auto_chop_speed` x1.6) | 17.6 | 10 s |

The one grill is the bottleneck: belt and arm upgrades only shorten the
wait for the first dish, cooking speed raises the rate. A second grill line
(a second valve onto a second grill and arm) is the next step for a bigger
dining room. In the whole-service run a two-guest table asked for 2.1
dishes a visit and stayed 0.8 minutes, about 2.6 dishes a minute while
occupied, so the base line keeps up with about five tables that are never
empty (more in practice, with the gaps between guests).

### Online

Everything runs on the host. A joining client sees tickets appear and clear
with nobody at the tables, dishes ride the belts, a guest take a dish off the
dining belt, plates come back to the dispenser (its count is in the fixture
state), and what is inside a chute or tube is hidden as on the host.

## Closing the loop (A4)

Package A4 joined the loading dock to the machines, so a restaurant that
runs itself no longer needs hands every morning, and mapped which dishes
machines can make.

### The Stocker feeds the machines

The Stocker (`StaffBrain._stocker`) still carries the morning delivery from
the dock onto shelves, cold food into fridges first. It now also keeps every
hopper, cold hopper and ice-box larder topped up with the food each is set to
hold. The rules, in order:

1. **A hopper running low or empty gets a crate**, if its food is on today's
   menu (and not crossed off the menu board): from the dock when one is
   there, otherwise from the shelves and fridges, part-used crates first,
   then the oldest. Pouring a crate into a part-used one leaves the rest in
   the Stocker's hands; it goes back on a shelf.
2. **The reserve.** One good crate of each food stays on the shelves and in
   the fridges for people cooking by hand, and a delivery of a food storage
   has none of goes there first. The Stocker takes that last crate only when
   the line would stop without it (the hoppers of that food are down to
   their last unit) **and** nobody is cooking with that food by hand (no
   player holds it, no station that no machine part feeds has it on it). So
   order about one crate a day more than the machines use, or the line runs
   on the reserve and a second hopper of the same food stands empty.
3. **Cold food stays cold**: food whose crate comes cold (`SupplyDef.needs_cold`)
   only goes into a cold hopper or larder, and back into cold storage; with
   only a warm shelf left it tries a cold hopper with room first. Nothing
   spoiled is fed to a machine.
4. **It carries only what something wants**: today's menu, or a hopper set
   to that food.
5. With nothing else to do it takes the **empty crates** stacked under
   hoppers back to the dock, where the driver collects them in the morning.

Anything a player is closer to and heading for is left to them. A player can
do every one of these by hand: GRAB a crate onto a hopper (swap an empty one,
or pour into a part-used one), USE with a crate to set what it holds.

### Two whole days, unattended

`tests/loop_test` builds the Main Street burger line (the worked layout
above without the dessert parts and spare-crate shelves, tomatoes in a cold
hopper) on the first evening, sets each hopper to its food, crosses potatoes
and coffee beans off the menu board (the line makes burgers and salads, not
fries or coffee), sets a standing order of one crate a day each of beef,
buns, lettuce and tomatoes on auto-order, adds two fridges to the storeroom,
hires a Stocker and a Busser (the dish drop and dishwasher bring the plates
back), and lets the next two days run as the game plans them (three stars,
the game's own guests). Days with trouble that needs hands (a jammed belt, a
broken grill, a grease fire) are left out: those always need a person.

| | Day 2 | Day 3 |
|---|---|---|
| Groups | 6 | 7 |
| Tickets served | 15 of 15 | 18 of 18 |
| Walked out | 0 | 0 |
| Profit | $88 (revenue $184, costs $96) | $86 (revenue $262, costs $176, rent day) |
| Hoppers filled by the Stocker | 8 | 5 |

At the end of day 3: no full crate left on the dock, no crate spoiled, no
food on the line run dry, 15 crates in storage and hoppers (no pile-up),
nothing on red, the money up. A group of four that found no table big
enough (the belt dining room has three-seat tables) is counted apart; at
most one a day is allowed.

**The steps a person still takes**, and whether they should stay:

| Step | Why the game asks | Keep it a person's? |
|---|---|---|
| The morning paper: pick a story or bin it | the prep countdown waits while the paper is open | Choosing the story should stay (it is a trade-off: cash, guests, a free delivery), but the countdown need not wait for it: open_restaurant already bins an unread paper. Request for the day/paper owner: let the countdown run while the paper is open. |
| Continue on the results screen | the day's numbers; the safe point for saves | Yes: it is the one moment the day is summed up. |
| Start the next day, from the evening | the evening is the only time to build, buy and rearrange | Yes: the restaurant is the puzzle, and the evening is when you change it. |
| Fixing the day's trouble (jams, breakdowns, fires, spills) | events need hands by design | Yes: that is the chaos people are there for. |

### The automation map

Every dish of the four restaurant types, read from the content
(`tools/dev/seed/20_recipes.gd`, `55_formats.gd`). "Full": crate to table
with no hands, with existing parts; "one hand step": machines do the rest;
✓ means a test here runs it end to end (`autodiner_test`, `loop_test`,
`making_test`), the others follow from the part rules above and the
appliance rules in MENUS.md.

The hand steps are kept on purpose (`Automation.hand_step`): machines never
hold a glass under a cocktail shaker (straining) or under a blender's jug
(pouring a shake or smoothie), and never put a whole pie or cake on the
dessert stand (cutting). The appliances themselves still work for machines
in every other way (a shaker shakes by itself, a stand's slices are plated
by a dispenser).

**Diner** (8 full / 2 one hand step / 0 by hand)

| Dish | Price | | Limit or rule |
|---|---|---|---|
| Classic Burger | $11 | full ✓ | ticket assembler, valves, grill, auto-choppers |
| Crispy Fries | $5 | full | auto-chopper, fryer, smart arm (crispy) |
| Garden Salad | $8 | full ✓ | the burger line's choppers (loop_test serves salads) |
| Coffee | $5 | full ✓ | cup dispenser, coffee machine |
| Tomato Soup | $8 | full | Auto-Stirrer |
| Club Sandwich | $14 | full ✓ | toaster pops itself; the assembler layers |
| Waffles | $10 | full ✓ | a machine-fed iron flips itself |
| Ice Cream Sundae | $8 | full ✓ | scoop arm |
| Apple Pie | $7 | one hand step: cutting | `hand_step` (dessert stand) |
| Milkshake | $7 | one hand step: pouring | `hand_step` (blender) |

**Coffee Shop** (8 / 2 / 0)

| Dish | Price | | Limit or rule |
|---|---|---|---|
| Coffee | $5 | full ✓ | cup dispenser, coffee machine |
| Latte | $7 | full ✓ | an assembler adds milk, the machine pours |
| Croissant | $7 | full ✓ | larder, oven, arm |
| Muffin | $6 | full ✓ | self-whisking bowl, the assembler serves the tray |
| Hot Chocolate | $7 | full | Auto-Stirrer |
| Toasted Bagel | $7 | full | toaster, assembler |
| Yogurt Parfait | $8 | full ✓ | the assembler layers |
| Affogato | $8 | full ✓ | the freezer scoops into a parked cup |
| Berry Smoothie | $8 | one hand step: pouring | `hand_step` (blender) |
| Cheesecake | $8 | one hand step: cutting | `hand_step` (dessert stand) |

**Pizza Parlor** (9 / 2 / 0)

| Dish | Price | | Limit or rule |
|---|---|---|---|
| Pizza | $13 | full ✓ | built raw by an assembler, baked whole |
| Garden Salad | $8 | full | auto-choppers |
| Soda | $3 | full | cup dispenser, fountain |
| Garlic Bread | $7 | full | toaster, assembler |
| Bruschetta | $9 | full | toaster, auto-chopper (dice), assembler |
| Gelato | $8 | full | scoop arm (A4: it now scoops whatever its tub holds) |
| Spaghetti | $14 | full | a machine-fed pasta pot lifts itself; assembler |
| Tiramisu | $10 | full | the assembler layers; chill cabinet |
| Calzone | $16 | full | fill on a counter from a belt, smart arm, the dough board folds by itself, oven |
| Lemonade | $6 | one hand step: straining ✓ | `hand_step` (shaker) |
| Pizza by the Slice | $6 | one hand step: cutting | `hand_step` (dessert stand) |

**Bar & Grill** (9 / 3 / 0)

| Dish | Price | | Limit or rule |
|---|---|---|---|
| Beer | $6 | full ✓ | cup dispenser, valve, tap |
| Soda | $3 | full | fountain |
| Chicken Wings (+ dip) | $10 | full ✓ | fryer; dip through its own valve (A4) |
| Crispy Fries | $5 | full | as the diner |
| Dark Ale | $8 | full | the ale tap is a drink machine like the beer tap |
| Onion Rings | $8 | full | auto-chopper, batter station, fryer |
| Nachos | $10 | full | assembler, broiler |
| Corn Dog | $11 | full | batter station, fryer, assembler (dip) |
| Fried Ice Cream | $9 | full ✓ | scoop arm to the batter station (A4), fryer, assembler |
| Mint Fizz | $9 | one hand step: straining | `hand_step` (shaker) |
| Sunset | $10 | one hand step: straining | `hand_step` (shaker) |
| Brownie | $8 | one hand step: cutting | `hand_step` (dessert stand) |

The choices, one line each:

- **Straining stays a person's job** because the shaken drinks are a timing
  skill (strain while ice-cold) and the bar's cocktails are among its best
  earners ($10, $9).
- **Cutting a whole pie or cake stays a person's job** so every restaurant
  type has a dessert that brings someone into the kitchen, while machines
  still bake it and plate the slices.
- **Pouring a shake or smoothie stays a person's job** so the diner and the
  coffee shop each keep a second hand-finished dish; the blender still
  blends by itself.
- **Layered dishes are the assembler's job, on purpose**: layering in order
  is exactly what the assembler's tray is for; a person can still build them
  by hand.

Do the hand-finished dishes earn more? At the bar and the coffee shop, yes
or level ($10/$9/$8 and $8/$8 against a top of $11 and $8). At the diner and
the pizza parlor, no: the pie and the milkshake ($7) and the lemonade and the
slice ($6) are among the cheapest, while the club sandwich ($14) and the
calzone ($16) are fully automatable. Left for the balance owner.

### The gaps, settled

- **Dip on the station bar's wings**: there was no way in on that layout,
  not a missing rule. A dip valve into the ticket assembler's free side
  makes wings with and without dip (`BAR_RIG`, ✓).
- **Strained drinks**: a cup dispenser beside a shaker would strain; kept a
  person's on purpose (above).
- **Fried ice cream**: the scoop arm only scooped plain ice cream and only
  for an assembler, blender or plate. It now scoops whatever its tub holds
  (gelato, vanilla) and hands a loose scoop to a batter station, but only
  while an open ticket needs one that nothing on the line ahead already
  covers, so a scoop never melts on the board (`FRIED_RIG`, ✓).
- **Layered dishes that only an assembler can build**: deliberate (above).
- Found on the way: a ticket assembler now gives a cup to the drink machine
  in front for a drink that is only poured (a plain coffee), and an empty cup
  in a drink machine (or in such an assembler's out spot) covers its ticket,
  so one isn't made twice; a coffee machine no longer lets a second cup be
  stacked onto the one it is pouring into; a hopper feeding a ticket
  assembler with no ticket is blue, not red.

No new part was needed.

### Other shapes

The burger line is one feed belt into a ticket assembler. These rigs
(`tests/autodiner_layout.gd`, run by `autodiner_test`) are built from the
same parts in other shapes, with tickets put on the rail at once (the coffee
rig: one every 8 s) and each dish taken off a heated pass at the end. One
character a cell: `H` hopper, `C` cold hopper, `v` order valve, `=` belt
(down), `<` `>` belts, `T` ticket assembler, `P` plate and `U` cup
dispenser, `a` arm, `h` heated pass.

**Pizza Parlor: two ovens on a splitter.** Baking is the slow step, so the
raw pizzas are shared between two ovens and the belts merge again.

```
  . . H . .      dough
  . . v . .
  . P = . .
  H v T v C      sauce, cheese
  . . = . .
  . O S O .      S splitter, O oven
  . a . a .
  . > = < .
  . . h . .
```

6 pizzas, the first after 14 s, about 19 a minute once running. Plans: the
ticket assembler and everything it needs (order valve, assembler, dish
dispenser, sorter, splitter, smart arm, grabber, hopper, cold hopper, belt),
$3,350; the second oven is an appliance ($180).

**Coffee Shop: one machine, two drinks.** Cups from a dispenser into a
ticket assembler, milk from a cold hopper into its side for a latte; it
hands every cup to the coffee machine in front.

```
  . C H . . .    milk, beans
  U T M a = h    M coffee machine
```

6 drinks (3 coffees, 3 lattes) as fast as the tickets come (one every 8 s,
7.7 a minute). Plans as the pizza line plus the heated pass, $3,530.

**Bar & Grill: fryer and tap, two branches merging.** Wings from the fryer
into the assembler's side, dip through a valve into the other side, plates
behind; beer from the tap (a cup let through only for a beer ticket) onto the
same belt out.

```
  C . . . . .    wings
  v . P . . .
  F a T v H .    F fryer, dip
  . . = . . .
  . . = a B H    B beer tap, kegs
  . . h . v .
  . . . . U .
```

8 dishes (3 beers, 5 wings, 3 with dip), the first after 5 s, about 16 a
minute. Plans as the pizza line, $3,350.

**Fried ice cream: a long chain.** Vanilla tubs into the freezer, the scoop
arm to the batter station, an arm to the fryer, an arm into the ticket
assembler (fudge through a valve, plates behind).

```
  C . . . . .
  Z s W a F .    Z freezer, s scoop arm, W batter station, F fryer
  . . . . a .
  . . h = T P
  . . . . v .    fudge
  . . . . H .
```

3 dishes, the first after 11 s, about 12 a minute. Plans $3,510 (with the
scoop arm).

The cheapest set of plans that allows a line is the part's plans and every
plan they need first (`AutodinerLayout.plans_for`). Without a ticket
assembler a line is much cheaper but makes one dish set by hand: a plain
assembler or a drink machine fed by a valve ($340 of plans for the
lemonade rig: belt, hopper, arm, dish dispenser).

### Is there a dominant strategy?

- **The ticket assembler with one order valve per ingredient solves every
  dish once owned.** Every rig above uses it, and after it the plain
  assembler has no use left. Proposed (for the balance owner, not done):
  give the plain assembler something the ticket one lacks, for example
  building faster (the ticket assembler pays for reading the rail), so a
  line making one dish all day is still worth building plainly.
- **The Buffer Shelf as a crate store** (the worked layout's spare crates)
  is mostly replaced by the Stocker; it keeps its use as a short queue
  between machines.
- **The Cellar Chute** (Main Street) would be the Stocker's natural
  shortcut from the storeroom, but the Stocker doesn't use it. Proposed
  small rule (not done): let the Stocker load a chute's top end when its
  bottom end faces a hopper set to that food.

## Known limits

- Bins are never fed by machines.
- The ticket assembler can't know about a dish a player is building by hand
  until it is finished.
- An assembler only finishes a dish whose station portion (a slice, a ladle
  of soup) arrives already on the dish; it can't fetch one.
- A guest reaches a dining belt from their chair or across their own table;
  a belt one cell further away is out of reach.
- There is no pre-rinse part: a sink loaded by machines still needs hands.
- A hatch stays in the layout if its wall is later knocked through; it does
  nothing there and is drawn only while the wall stands.
- An order valve holds one thing at a time: two kinds through one valve wait
  behind each other. One kind per valve.
- The Stocker restocks hoppers from the dock and storage (see "Closing the
  loop"); it doesn't load a cellar chute's top end, and a hopper of food
  that comes in loose (planters, the food printer) is filled by hand.
- One coffee machine fed by a ticket assembler (the coffee rig) is solid
  with tickets arriving one at a time; a burst of mixed coffee and latte
  tickets all at once once put milk in one cup twice and stalled. Not fixed.
