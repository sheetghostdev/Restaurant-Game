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
5. **Guests' tables are off limits** until serving machines exist.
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

## Known limits

- Machines don't serve guests, plate dishes or return dishes yet (Machines
  II). Bins are never fed by machines.
- A hatch stays in the layout if its wall is later knocked through; it does
  nothing there and is drawn only while the wall stands.
- Lamps rely on colour plus the status words; there is no shape cue for
  colour-blind players yet.
