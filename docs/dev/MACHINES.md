# Machines

How machine parts work, the rules they all keep, and how to build a new
one. Package A1 (Machines I) built the kit for moving, feeding and deciding;
later machines (assemblers, serving, dish return) build on the same pieces.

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
   plain-words line when you look at it:

| Lamp | Means | Examples |
|---|---|---|
| green | working | "Carrying tomato", "Moving fries (crispy)", "3 potatoes left" |
| amber | waiting for something | "Waiting for something behind me", "Waiting for a tomato", "Empty: swap in a fresh crate" |
| red | blocked, jammed or broken | "Nothing behind me", "Nothing in front of me", "A wall is in the way (fit an item hatch)", "The flat-top grill in front is full", "Jammed: hold USE to clear it", "No power" |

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
| Grabber Arm | `grabber` | $120 | `bp_grabber` (belt) | $90 | day 2, 1.5★ | `arm_speed`, 1.4 s |
| Buffer Shelf | `buffer_shelf` | $60 | `bp_buffer_shelf` (belt) | $100 | day 3, 1.5★ | `belt_speed`, 0.8 s |
| Auto-Chopper | `auto_chopper` | $260 | `bp_auto_chopper` (arm) | $160 | day 3, 2★ | `auto_chop_speed` |
| Splitter | `splitter` | $110 | `bp_splitter` (belt) | $150 | day 3, 2★ | `belt_speed`, 0.8 s |
| Long Arm | `long_arm` | $170 | `bp_long_arm` (arm) | $180 | day 4, 2.5★ | `arm_speed`, 1.4 s |
| Cold Hopper | `cold_hopper` | $180 | `bp_cold_hopper` (hopper) | $200 | day 4, 2.5★ | `arm_speed` |
| Belt Bridge | `belt_bridge` | $120 | `bp_belt_bridge` (splitter) | $220 | day 5, 3★ | `belt_speed`, 1.1 s |
| Smart Arm | `smart_arm` | $190 | `bp_smart_arm` (arm) | $260 | day 5, 3★ | `arm_speed`, 1.4 s |
| Sorter | `sorter` | $150 | `bp_sorter` (splitter + smart arm) | $320 | day 6, 3.5★ | `belt_speed`, 0.8 s |
| Item hatch | (in a wall) | $25 | needs `bp_conveyor` | | calm phases | |

The Workshop draws these in four steps: belt; arm, hopper, buffer, splitter;
chopper, long arm, cold hopper, bridge, smart arm; sorter.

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
  chilled like a fridge, while it has power.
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

## Saves

Machine state is saved with each fixture: lamp and status (`l`, `w`), filter
(`f`), a belt's jam (`j`) and entry side (`e`), a splitter's next output
(`n`), a bridge's crossing direction (`h`). Every key is optional, so saves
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
| Dish Drop | `dish_drop` | $110 | `bp_dish_drop` (belt) | $120 | day 3, 2★ |
| Heated Pass | `heated_pass` | $140 | `bp_heated_pass` (belt) | $160 | day 3, 2.5★ |
| Order Pad | fitted to a table | $40 a table | `bp_order_pad` (board) | $180 | day 4, 3★ |
| Dining Belt | `dining_belt` | $95 | `bp_dining_belt` (pass + splitter) | $300 | day 5, 3.5★ |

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

## Known limits

- Bins are never fed by machines.
- A guest reaches a dining belt from their chair or across their own table;
  a belt one cell further away is out of reach.
- There is no pre-rinse part: a sink loaded by machines still needs hands.
- A hatch stays in the layout if its wall is later knocked through; it does
  nothing there and is drawn only while the wall stands.
- Lamps rely on colour plus the status words; there is no shape cue for
  colour-blind players yet.
