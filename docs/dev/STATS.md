# Stats, upgrades and blueprints

Upgrades (and later machine parts, places and stories) change the game through
**named stats**. A system keeps its own base number and asks how much it has
been changed:

```gdscript
world.stats.mul(&"belt_speed")   # multiplier, 1.0 when nothing changes it
world.stats.add(&"bin_capacity") # addition, 0.0 when nothing changes it
Stats.mul_of(world, &"tips")     # same, but safe with a null world
stat_mul(&"cook_speed")          # inside any FixtureComponent
```

Stats come from **sources**: `world.stats.set_source(&"upgrade:belt_gearbox",
{&"belt_speed": {"mul": 1.25}})`, `clear_source(id)`, `clear_sources("prefix:")`.
Multipliers from different sources multiply; additions add up. `changed` fires
after every real change. The host owns them: `BuildManager` rebuilds the
`upgrade:<id>` sources from owned levels whenever one is bought and on load,
and every change is published on the `stats` shared channel, so clients read
the same numbers. Stats are never saved.

## Stats in use

| Stat | Kind | Base value | Read by | Changed by |
|---|---|---|---|---|
| `cook_speed` | mul | cook profile `rate` × appliance `speed` | `Cooker.server_tick` | Hotter Burners (+12%/level) |
| `chop_speed` | mul | 1 s of work per second held (× worker speed) | `Processor.perform` (cutting boards) | Sharp Knives (+20%/level) |
| `auto_chop_speed` | mul | `Processor.auto_speed` 0.45 | `Processor.server_tick` (auto-chopper) | Hardened Blades (+30%/level) |
| `wash_speed` | mul | sink `wash_time` 1.25 s a dish; dishwasher `cycle_time` 8 s | `Sink.perform`, `Dishwasher.server_tick` | Pro Scrubbers (+20%/level) |
| `patience` | mul | archetype patience × difficulty × decor | `CustomerGroup._set_wait` | Warm Welcome (+10%/level); crew size (source `crew`, ×1.25 solo … ×0.90 for six); easing (source `comeback`) |
| `tips` | mul | 25% of the bill × satisfaction² × bonuses | `CustomerGroup.serve` | Smart Uniforms (+10%/level) |
| `eat_speed` | mul | recipe `eat_time` / archetype `eat_speed` / decor | `CustomerGroup.serve` | Quick Bills (+8%/level) |
| `mess` | mul | archetype `mess` × (1 − tidy decor) | `CustomerGroup._pay` | Wipe-clean Tables (−15%/level) |
| `supply_price` | mul | `SupplyDef.price` | `DeliveryManager.supply_price` (truck orders, rush orders), `FoodPrinter.unit_price`, catalog | Supplier Loyalty Card (−5%/level) |
| `rush_markup` | mul | the 50% rush surcharge (`RUSH_MARKUP` 1.5) | `DeliveryManager.rush_price`, catalog | Courier Contract (×0.7, ×0.4) |
| `spoil_rate` | mul | 1 s of spoiling per second out of the cold | `Item.server_tick`, `CrateItem.server_tick` | Ice Packs (−15%/level) |
| `fire_spread` | mul | a fire jumps to a neighbour every 10 s | `Flammable.server_tick` | Fire-safe Hoods (−25%/level) |
| `repair_speed` | mul | `Breakable.repair_time` 3.5 s | `Breakable.perform` | Pro Toolkit (+30%/level) |
| `bin_capacity` | add | `TrashBin.capacity` 12 (large bin 26) | `TrashBin.capacity` getter | Bigger Bin Bags (+4/level) |
| `staff_speed` | mul | `StaffDef.work_speed` and `walk_speed` | `Worker.work_speed` / `Worker.speed` getters | Staff Training (+10%/level) |
| `staff_wage` | mul | `StaffDef.daily_wage` | `StaffManager.pay_wages`, catalog | Staff Canteen (−10%/level) |
| `belt_speed` | mul | `Conveyor.travel_time` 1.1 s; bridge 1.1 s; splitter, sorter and buffer shelf 0.8 s; order valve 0.8 s, overhead rail 1.1 s (A2) | their `travel_time` getters (see `docs/dev/MACHINES.md`) | Belt Gearbox (+25%/level) |
| `arm_speed` | mul | `Grabber.interval` 1.4 s (grabber, long and smart arms; clockwork arm 2.1 s); `Hopper.interval` 1.4 s (and the ice-box larder); A2: `DishDispenser.interval` 1.2 s, `ScoopArm.interval` 2.6 s, `Assembler.place_time` 0.6 s a layer | their `interval` / `place_time` getters | Servo Motors (+20%/level) |
| `guests` | mul | groups from `CustomerManager.expected_groups` (see PROGRESSION.md) | `CustomerManager.expected_groups` | crew size (source `crew`, ×0.70 solo … ×1.85 for six), easing (source `comeback`, ×0.8 / ×0.65) |
| `rep_loss` | mul | stars lost per walkout (0.12 × weight) and for unhappy guests | `DayManager.record_group` | easing (source `comeback`, ×0.8 / ×0.65) |
| `player_speed` | mul | player move speed | `player_character.gd`: walk speed and dash speed (so dash distance); the network movement limits scale with it | nothing yet |
| `truck_delay` | mul | a traffic jam holds deliveries up 40 s (Main Street) | `PlaceHazards` | Back-alley Route (×0.25) |
| `power_dip` | mul | a power dip stops powered machines for 12 s (Main Street) | `PlaceHazards.halts` | Backup Generator (×0.4, then none) |
| `tunnel_dark` | mul | a tunnel darkens the train and slows chopping and washing by 45% | `PlaceHazards` | Battery Lamps (×0.3) |
| `track_rough` | mul | rough track topples dish stacks of 3+ | `PlaceHazards._rattle` | Sprung Bogies (×0.4, then none) |
| `gravity_drift` | mul | a gravity hiccup drifts loose floor items up to 2.2 m | `PlaceHazards._start_drift` | Magnetic Floor Plates (×0.35, then none) |
| `flare_pause` | mul | a solar flare stops planters and the printer for 16 s | `PlaceHazards.halts` | Flare Shielding (×0.4, then none) |
| `menu_appeal` | mul | `CustomerManager.expected_groups` (the day's guests) | `expected_groups` (`# hook: C1`) | the menu: +6% per dish on it beyond the starters (`OrderManager`, source `menu:cookbook`; see `docs/dev/MENUS.md`) |
| `menu_spend` | mul | every dish's price × archetype spend | `CustomerGroup.serve` | the menu: +3% per dish beyond the starters (same source) |

Not routed through stats yet: the Morning Paper's day effects
(`DayManager.rep_mult()`, `tips_mult()`, `equip_mult()`) stay in `DayManager`
and are applied next to the stats (tips are `… × tips_mult() × mul(&"tips")`).
Train market stalls (`TrainLine`) still charge the plain supply price.

## Adding a stat

1. Read it where the number is used: `base * world.stats.mul(&"my_stat")` (or
   `stat_mul()` in a component, `Stats.mul_of(world, …)` anywhere a world may
   be missing). Mark the line `# hook: <package>` if the file isn't yours.
2. Add plain words for it to `Stats.WORDS` (`["… %s faster", "… %s slower"]`),
   so the catalog can describe upgrades that change it.
3. Add a row to the table above.

## Adding an upgrade

In your own seed module (`tools/dev/seed/NN_topic.gd`):

```gdscript
s._upgrade("belt_gearbox", "Belt Gearbox", "machines", [80, 180, 360],
	{"belt_speed": {"mul": 0.25}},          # per level: +25%, +50%, +75%
	"A faster gear for every conveyor belt.",
	{"requires_blueprint": "bp_conveyor", "icon": "fixture:conveyor"})
```

- `category`: kitchen, service, supply, building, staff or machines (the
  Upgrades tab's families).
- `prices`: one per level; its length is the number of levels. Pass
  `"max_level": 0` in opts for something bought again and again.
- `effects`: stat → `{"mul": step}` (level L gives 1 + step × L), `{"add":
  step}` (step × L), or an Array with the value at each level
  (`{"mul": [0.7, 0.4]}`).
- `grants`: one-off effects per purchase that aren't stats:
  `extra_plates`, `extra_mugs`, `extinguisher` (see
  `BuildManager._apply_upgrade`; add a case there for a new kind).
- Gates: `requires` + `requires_level` (another upgrade), `requires_blueprint`,
  `unlock_stars`, `unlock_day`, `only_theme`.

Buying is `Net.request("buy_upgrade", [id])`; `world.build.upgrade_level(id)`
reads the level; `upgrade_lock_reason(u)` says why it can't be bought.

## Adding a blueprint

```gdscript
s._blueprint("bp_splitter", "Splitter", 120.0, ["splitter"],
	"Sends every other item left.", {"requires": ["bp_conveyor"], "unlock_stars": 2.0})
```

Fixtures listed in `unlocks` are hidden from the Equipment tab, left out of
supplier deals and refused by `buy_fixture` until the plans are owned
(`world.build.has_blueprint(id)`). A fixture can also name its plans itself
with `FixtureDef.blueprint`; `ContentDB` links the two either way. The
Workshop tab draws plans in steps by their `requires` depth. Buying is
`Net.request("buy_blueprint", [id])`.

## Adding a seed module

Create `tools/dev/seed/NN_topic.gd`:

```gdscript
extends RefCounted

static func run(s) -> void:
	s._fixture("splitter", "Splitter", "res://scenes/automation/splitter.tscn", "automation", 90.0, "…")
```

Modules run in name order with the seed tool as `s` (helpers: `_cook`,
`_item`, `_supply`, `_recipe`, `_fixture`, `_arch`, `_room`, `_expansion`,
`_staff_def`, `_upgrade`, `_blueprint`, `_event`, `_format`, `_location`). A
typed local from a helper needs an explicit type (`var c: CookProfile =
s._cook(…)`), since `s` is untyped. Then `tools/dev/gd.sh seed` and commit the
generated `resources/`.

## Saves

`BuildManager.save_data()` is `{"upgrades": {id: level}, "blueprints": [ids]}`.
`load_data` accepts `{}`; old saves' repeat counts become levels; an upgrade
saved under its grant name (`"extra_plates"`) maps to the upgrade that grants
it; unknown ids are skipped with a warning; a save without `blueprints`
keeps the plans for every machine already in the restaurant.
