# Menus: the cookbook, courses, plating and menu appliances

How a restaurant's menu grows (package C1), and how to add ingredients,
dishes, courses, plate layouts and appliances without touching engine code.
Everything below is seed data (`tools/dev/seed/`) unless it says otherwise;
run `tools/dev/gd.sh seed` afterwards and commit the generated `resources/`.

## How it plays

- A restaurant opens with its type's **starter menu** (`RestaurantFormatDef.menu`).
  Starters are always known and always on the menu.
- Its **cookbook** (`RestaurantFormatDef.cookbook`) lists the dishes it can
  learn. In the catalog's **Menu** tab the player learns one (a one-off
  `RecipeDef.learn_price`, gated by `unlock_day` and `learn_stars`), then puts
  learned dishes on or off the menu. At most `menu_cap` dishes (8) are on at
  once. The menu can only change outside service.
- Each dish on the menu beyond the starters raises the stats `menu_appeal`
  (+6% guests: `CustomerManager.expected_groups`) and `menu_spend` (+3% on
  every bill: `CustomerGroup.serve`). The cost is stock, steps and
  equipment: `RecipeDef.needs` names the appliances, and the Menu tab says
  when one is missing.
- **Courses** (`RecipeDef.course`): `starter`, `main`, `dessert`, `drink`.
  Guests pick their food from mains and starters, sometimes add a starter
  (`CustomerManager.STARTER_CHANCE`), and maybe a drink. Desserts are never
  ordered in the first round.
- **The dessert round.** When a table has finished its mains, a dessert is on
  the menu and service is still on, each guest wants dessert with the
  format's `dessert_chance[archetype]` (`"*"` for the rest). If anyone does,
  the group goes back to thinking, then waves ("Ready to order dessert!").
  Taking the order makes new tickets (`"round": 2`) with a shorter patience
  (`CustomerGroup.DESSERT_PATIENCE`). The empty plates are still on the
  table: serving dessert swaps the empty plate into the server's hands. The
  group pays once, for both rounds, when they leave. If the dessert wait runs
  out they give up on dessert (`_skip_dessert`): tickets cancelled and
  counted as missed, they pay in full for what they ate, the verdict drops,
  but it is **not** a walkout. Day stats: `dessert_rounds`, `desserts`,
  `desserts_missed`.

State lives in `OrderManager` (node `Systems/Orders`): `learned`, `active`,
saved as the `Orders` section (`{"l": [...], "a": [...]}`); a save without it
loads with the starter menu; unknown ids are skipped. Requests: `learn_dish`
`[id]`, `menu_dish` `[id, on]`. Clients get it on the `cookbook` channel.
`RecipeManager.menu` is the active menu everything matches against;
`RecipeManager.menu_ids(format)` is what `Content.menu_for` and
`Content.menu_ingredients` read (menu board, food printer, planters).
`Content.supplies_for` lists, for the running restaurant, only the supplies
today's menu uses (the format's `supplies` must hold everything its whole
cookbook needs).

## Add an ingredient

In `tools/dev/seed/10_ingredients.gd` (or your own module):

```gdscript
s._item("apple", "Apple", "food", "apple", Color("d8433a"), ["choppable", "fruit"],
	{"chop_into": &"apple_sliced", "chop_work": 1.1, "unit_cost": 0.35,
	"description": "Slice it on a cutting board for pie filling."})
s._supply("supply_apples", "Apples", "apple", 8, 4.0, "crate", false, 0, "8 crisp apples.")
```

- Tags: `choppable` (+ `chop_into`), `plateable` (can go on a dish),
  `ovenable` (the oven takes it), `toastable` (the toaster), `prepared`
  (thrown away at the end of the day), `batch`, `tub`, `cuttable`, `soup`.
- Cold chain: `"perishable": true, "spoil_seconds": N` and a `crate_cold`
  supply with `cold = true`. Ice cream also has `melt_seconds` (melts on a
  dish out of the freezer: quality drops, then "Melted").
- Add the supply to every format that needs it (`supplies` in
  `55_formats.gd`).
- **Model**: a case in `ModelsFood2.build()` (`scripts/art/models_food2.gd`),
  about 0.25 m, resting on y = 0, chunky, saturated. Anything that cooks is
  modelled pale: the cook profile's colour is multiplied in. Check it with
  `tools/dev/gd.sh gallery out.png --keys=apple` or the dish gallery below.

Ways an ingredient can be prepared (all data):

| How | Fields | Where |
|---|---|---|
| Chopped | `chop_into`, `chop_work` | cutting board, auto-chopper |
| Cooked | `cook_profile` (heat `grill`, `fryer`, `oven`, `toast`, `waffle`, `simmer`, `brew`, `pour`) | Cooker, toaster, waffle iron, pot |
| Poured in as something else | `becomes` (batter becomes a waffle) | waffle iron |
| Whisked into a batch | `mixed_from`, `mix_work` | mixing bowl |
| Made at a station | `made_of`, `made_at` (`pot`, `pan`, `blender`), `made_work` | soup pot, milk pan, blender |
| Filled by hand | on the shell: `fill_with`, `fill_into` | anywhere it sits, by hand or belt |
| A batch served a portion at a time | `portions`, `portion_item`, `portion_style` (`spots`, `cake`, `level`), `base_model`, `portion_work` (hold USE per portion), `cut_work` + `cut_model` (cut on the dessert stand first) | |

A batch's portions keep the batch's cook value, so a slice of a burnt pie is
burnt. Give a hand-filled batch `made_of` too (with no `made_at`), so the
menu board and the recipe book know what it is made of.

## Add a dish

In `tools/dev/seed/20_recipes.gd`:

```gdscript
_dish(s, "apple_pie", "Apple Pie", "plate", ["pie_slice"], ["ice_cream"], 7.0, 1.1, 9.0, Color("d99a55"),
	["Slice apples", "Fill a pie shell", "Bake it whole", "Cut it into six", "Serve a slice"],
	{"short_name": "Pie", "course": "dessert", "learn_price": 140.0, "unlock_day": 3,
	"needs": [&"oven", &"dessert_stand"], "extra_price": 2.0})
```

Arguments: id, name, container (`plate` or `mug`), required, optional
extras, price, popularity, eating time, icon colour, the steps. Options:
`course`, `learn_price`, `learn_stars`, `unlock_day`, `needs`, `layered`,
`fill_model`, `plating`, `extra_price`, `short_name`, `description`.

- Matching: required ⊆ contents ⊆ required ∪ optional. An id listed twice
  is needed twice (two slices of toast).
- `layered = true`: the required items go on in exactly that order (club
  sandwich, parfait). Anything else is refused.
- Then add the id to a format's `cookbook` (or `menu` for a starter) in
  `55_formats.gd`. Price it by the work: count the steps, the waits and the
  appliances (the coffee shop's prices were raised for this: it used to earn
  about half as much per dish).
- The recipe book builds its page from the item data (chopped, cooked,
  batch, station, filled, scooped, layered). The icon is the plated dish.
- Test it: add a `make_<dish>()` to `tests/menu_test.gd` that makes it from
  raw items with `grab`/`use`, and put the id in that restaurant's list.

## Add a course

Courses are the four names in `RecipeDef.course` and
`RecipeManager.COURSE_ORDER` / `COURSE_NAMES`. The ordering rules live in
`CustomerManager.choose_orders` (first round), `choose_dessert` and
`CustomerGroup._start_dessert_round` / `_take_dessert_order` (second round).
A new course needs a decision there about when guests order it.

## Add a plate layout

Plates are laid out by `DishPlating.lay_out` from data:

1. The **leading item** (highest `plate_rank` among the contents) picks the
   style: `plate_style` (`burger`, `pizza`, `fries`, `salad`, `wings`,
   `sandwich`, `waffle`, `pie`, `cake`, `bagel`, `bowl`, `sundae`). A
   matching recipe's `plating` overrides it. No leader: `ring` (side by
   side round the middle).
2. Every item says how it is drawn in a style, in `ItemDef.plating`:

```gdscript
"plating": {"burger": {"yaw": 0.3, "height": 0.05, "order": 1},
	"pizza": {"model": "pizza_cheese", "tint": "dough", "height": 0.006, "order": 2}}
```

Keys: `model` (default: the item's model), `pos` (Vector3, `y` is added to
the stack height), `yaw`, `scale` (float or Vector3), `height` (raises what
comes next), `order` (bottom to top; equal orders keep the order they went
on, which is how layered dishes stack), `base` (an untinted model under it:
the fry boat, the soup bowl), `base_yaw`, `cap` (drawn on top of the whole
stack, tinted like this item: the bun's top), `tint` (take another item's
cook colour: pizza toppings brown with the dough). `"*"` applies to every
style. Items with no spec for the style sit on the side.

Drinks: `vessel` (its own glass, e.g. `beer_pint`; `vessel_levels` for the
`_1.._3` drunk variants), `mug_fill` + `mug_rank` (the surface in a mug;
`mug_tint` to colour it by cooking), `RecipeDef.fill_model` (the latte's
foam heart once it is a latte). A glass that shows layers (the parfait) draws
each content's `"glass"` spec bottom up.

Check the look: `tools/dev/dish_gallery.tscn` renders plated recipes and
items at kitchen scale:

```
godot --path . res://tools/dev/dish_gallery.tscn -- --shot=out.png --format=diner
godot --path . res://tools/dev/dish_gallery.tscn -- --shot=out.png --items=apple_pie:cooked:cut,waffle:raw
```

(It needs a rendering driver; run it the way `tools/dev/gd.sh gallery` runs
the model gallery.)

## Add an appliance

1. **Model** in `ModelsMenuKit` (`scripts/art/models_menu_kit.gd`): 1 × 1 m,
   working face +Z, worktop at `ModelsKitchen.H` (0.8 m); reuse
   `ModelsKitchen.cabinet/worktop/knob`. Moving parts (a lid, a lever, a
   spinning body) are separate model keys on their own nodes.
2. **Scene** `scenes/appliances/<id>.tscn`: the fixture script, a `Model`,
   then the slots. **Slot 0 is always an "out" spot** that accepts only
   `__station_out`: the station parks finished dishes there for machines.
   The working slots come after it (`MenuStation.work_slot`, default 1).
   Food in a slot is drawn 1.55× its size; `display_scale = 0.645` shows it
   at true size (inside a pot).
3. **Component**: extend `MenuStation`
   (`scripts/fixtures/components/menu_station.gd`). It gives you the
   ingredient list (`added`, `can_add`, `add_ingredient`, `result_for`),
   `make_batch`, `ready_batch`, `can_fill` and the machine rules:
   - `auto_insert(item)`: an ingredient goes in; an empty dish is parked in
     the out spot and filled (`on_dish_parked`, `accepts_dish`).
   - `auto_extract()`: only a finished dish from the out spot
     (`is_finished`). Override both if the product is the item itself (the
     toaster releases only popped toast; the waffle iron only a flipped,
     golden waffle).
   - Loaded by a machine (`machine_fed`), a station does its own hand work
     slowly (`auto_speed`): blending, cutting, scooping, flipping. A pot is
     never stirred by a machine: keep the bowls coming or it boils over.
4. **Definition** in `tools/dev/seed/32_menu_equipment.gd` with
   `s._fixture(...)` (price, `powered`, `can_break`, `collision_height`), and
   the fixture id in the dishes' `needs`.

The appliances so far:

| Appliance | Component | What makes it fun |
|---|---|---|
| Soup Pot, Milk Pan | `SimmerPot` | heats by itself; simmering is right; hold USE to stir it back from a boil or it boils over (spill, ruined pot: GRAB to tip it out) |
| Blender | `Blender` | hold USE to blend: you are holding the lid; let go and it flies off and empties the jug on the floor |
| Ice Cream Freezer | `IceCreamFreezer` | hold USE to scoop; scoops melt on the plate in under a minute |
| Dessert Stand | `DessertStand` | a whole baked pie or cake is cut into six (hold USE), then one slice per plate |
| Toaster | `Toaster` | press the lever; it pops up golden by itself; push it down again and it darkens |
| Waffle Iron | `WaffleIron` | flip the iron when it beeps or the bottom burns |

## The two restaurants as built

| Diner | Course | Price | Learn | Step | Appliance |
|---|---|---|---|---|---|
| Classic Burger | main | $11 | starter | grill, stack | grill |
| Crispy Fries | starter | $5 | starter | chop, fry | fryer |
| Garden Salad | starter | $8 | starter | chop two | cutting board |
| Coffee | drink | $5 | starter | brew | coffee machine |
| Tomato Soup | starter | $8 | $60 | simmer, stir, ladle | Soup Pot |
| Club Sandwich | main | $14 | $100, day 2 | toast, stack in order | Toaster |
| Waffles | main | $10 (+$1.5 syrup) | $90, 1.5★ | flip at the beep | Waffle Iron |
| Ice Cream Sundae | dessert | $8 | $80 | scoop, serve before it melts | Ice Cream Freezer |
| Apple Pie | dessert | $7 a slice (+$2 ice cream) | $140, day 3 | fill, bake whole, cut | oven, Dessert Stand |
| Milkshake | drink | $7 | $80, day 2 | blend holding the lid | Blender, freezer |

| Coffee Shop | Course | Price | Learn | Step | Appliance |
|---|---|---|---|---|---|
| Coffee | drink | $5 | starter | brew | coffee machine |
| Latte | drink | $7 | starter | milk, brew | coffee machine |
| Croissant | main | $7 | starter | bake | oven |
| Muffin | main | $6 | starter | whisk, bake a tray | mixing bowl, oven |
| Hot Chocolate | drink | $7 | $50 | heat, stir, pour | Milk Pan |
| Berry Smoothie | drink | $8 | $80 | blend holding the lid | Blender |
| Toasted Bagel | starter | $7 | $60 | toast | Toaster |
| Yogurt Parfait | starter | $8 | $70, day 2 | layer in order | — |
| Cheesecake | dessert | $8 a slice (+$1.5 berries) | $140, 1.5★ | whisk, bake whole, cut | mixing bowl, oven, Dessert Stand |
| Affogato | dessert | $8 | $90, day 3 | scoop, pour coffee over, be quick | freezer, coffee machine |
