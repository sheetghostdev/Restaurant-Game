# Upgrades and plans: the whole tree

Everything a restaurant can buy to run better (upgrades) or to unlock machine
parts (plans in the Workshop): what exists, what it costs, when it opens, and
how a career is paced across them. Package U1 wrote this and the tests that
keep it true (`tests/unlocks_test`, `tests/stats_test`). The numbers are
reasoned from `docs/dev/PROGRESSION.md`, not played: the balance package
should tune them with a simulated player (see "Least sure" at the end).

The tables below are printed from the real content; regenerate them with
`tools/dev/gd.sh run res://tools/dev/unlocks_report.tscn`.

## 1. What was there before (the inventory)

**27 upgrades** (21 for every place, 6 for one place each) in six families,
**28 plans** in a tree three columns wide, built by four packages that never
saw each other's prices:

| Family | Upgrades before | Levels |
|---|---|---|
| Kitchen | Hotter Burners, Sharp Knives, Pro Scrubbers | 9 |
| Service | Six More Plates, Four More Cups (repeatable), Warm Welcome, Smart Uniforms, Quick Bills | 9 and two repeatable |
| Supply | Supplier Loyalty Card, Courier Contract, Ice Packs; Back-alley Route (Main Street) | 9 |
| Building | Fire-safe Hoods, Pro Toolkit, Bigger Bin Bags, Wipe-clean Tables; Backup Generator (Main Street), Battery Lamps and Sprung Bogies (train), Magnetic Floor Plates and Flare Shielding (station) | 12 |
| Staff | Staff Training, Staff Canteen | 5 |
| Machines | Belt Gearbox, Servo Motors, Hardened Blades | 8 |

Plans: belt, hopper, arm, buffer shelf, auto-chopper, splitter, long arm, cold
hopper, belt bridge, smart arm, sorter (A1); dispensers, stirrer, scoop arm,
assembler, order valve, ticket assembler (A2); one Main Street, two train and
two station parts (A2); table board, dish drop, heated pass, order pads, dining
belt (A3).

### What was wrong with it

1. **Upgrades re-locked on a bad day.** `upgrade_lock_reason` compared the
   current rating (`economy.reputation`); plans had been fixed to the best
   rating reached, upgrades and expansions had not. Fixed in one place:
   `BuildManager.stars_best()`, used by upgrades, plans, expansions and
   supplier deals.
2. **Nothing was priced against anything.** The three starter plans cost
   $200 but the arm needed 1.5 stars, which a crew gets about day 4; the
   assembler plans sat at "day 5, 3 stars" and the ticket assembler at "day 8,
   4.5 stars" (about day 30 at the climb in `PROGRESSION.md`), so the day gate
   promised something the star gate then withheld for weeks.
3. **Nothing dear existed.** The dearest upgrade level was $700 and the whole
   tree $13,800 (27 upgrades); a crew sets aside about $4,000 by day 20, so
   the tree was finished by about day 40 and had no big goal in it. Late money
   had nowhere to go.
4. **Whole areas had no upgrades at all.** Nothing for the newer machines
   (assembler, dispensers, order valve, ticket assembler, dining belt, heated
   pass, hoppers), nothing for staff jobs, nothing for rent, building costs
   or equipment prices, nothing for order pads, desserts or the queue, and
   the train's market and the station's printer and planters had no discount.
5. **A stat nobody could change.** `player_speed` existed (the network limits
   scale with it) and no upgrade touched it; `menu_spend` and `menu_appeal`
   had no plain words, so any upgrade changing them would have printed
   "menu_spend up: 5%".
6. **Descriptions that lied.** Servo Motors said "grabber arms" while the stat
   also drives hoppers, dispensers, scoop arms and assemblers.
7. **Dead grant.** `extinguisher` is a grant `BuildManager` understands and no
   upgrade uses it (left in, harmless).
8. **First goals missing in two places.** On the train and the station
   nothing open on day 1 or 2 cost more than $160, so the first evening had
   nothing to save for. (Main Street has the $300 patio.)
9. **The Workshop was a three-column table** that wrapped into bands; with 28
   plans it was three screens tall with no picture of what a part does and
   no hint of what a locked plan needed besides one line.
10. **Duplicates:** none that overlap in effect. Two ways to speed arms and
    belts exist on purpose (a general gearbox and the dining belt's own);
    `tests/unlocks_test` fails if two upgrades ever change the same stat.

## 2. What is there now

**56 upgrades** (47 for every place plus 9 place-only), **122 levels**, and
**28 plans** on six branches. Every upgrade changes at least one named number
through `world.stats` (or hands over dishware) and every one of those
numbers is read by a system; `tests/unlocks_test` buys every level of every
upgrade and measures the real number (belt travel time, a rack's capacity, a
planter's growth, the rent, a stall's price...).

| Family | Upgrades | Levels | Cost of every level | Place-only |
|---|---|---|---|---|
| Kitchen | 6 | 17 | $4,630 | |
| Service | 10 (2 repeatable) | 23 | $9,570 | |
| Supply | 10 | 24 | $6,570 | 4 (street 1, train 1, station 2) |
| Building | 13 | 27 | $11,350 | 5 (street 1, train 2, station 2) |
| Staff | 7 | 16 | $3,830 | |
| Machines | 10 | 28 | $13,840 | |
| **All** | **56** | **122 + repeats** | **$50,100** | **9** |

A restaurant sees the 47 general upgrades plus its own place's (49 on Main
Street, 50 on the train, 51 on the station). Plans: 22 general, 2 for Main
Street, 2 for the train, 2 for the station: 24 on sale in each place, $7,000
in all.

### Gates, in one rule

* `unlock_day`: the day number has been reached.
* `unlock_stars`: **the best rating the restaurant has ever reached**
  (`Career.stars_reached()`), never today's. Dropping to 0.6 stars after a
  disaster re-locks nothing (tested for every gated upgrade, plan and
  expansion).
* `requires` / `requires_level`: another upgrade at a level.
* `requires_blueprint`: plans in the Workshop. Machine upgrades need the plans
  for the part they speed up.
* `only_theme`: one place only; the others never see it.

Rule of thumb used for the numbers: **days gate the first week, stars gate
the rest.** A competent crew's rating climbs from 1 to 3 stars in two weeks
(`PROGRESSION.md`), so a gate of 2.5 stars is "about day 10", 3 is "about day
14", 3.5 is "about day 18", 4 is "about day 22". Nothing essential sits above
1.5 stars: the belt, hopper, arm, table board, auto-chopper, dish drop, buffer
shelf and the first two rooms are open to a crew stuck at 1.5.

### The numbers a crew gets

Cumulative money set aside (from the model in section 5): **$270 by day 3,
$870 by day 7, $2,450 by day 14, $3,990 by day 20.** What that buys, if the
crew shops for machines first:

| By | Set aside | A sensible shopping list |
|---|---|---|
| Day 3 | $270 | Belt, hopper and arm plans ($200) and Sharp Knives ($60). Or, for a crew that wants hands first: Warm Welcome, Rubber Gloves, Door Snacks, Bigger Bin Bags, Sharp Knives. |
| Day 7 | $870 | Chopper and splitter plans ($310), dish dispensers ($140), Staff Training 1, Belt Gearbox 1, Hotter Burners 1, Deeper Racks 1: the first machine line is built and running. 2 stars is reached this day. |
| Day 14 | $2,450 | The assembler ($420, open since day 10 at 2.5 stars) with smart arm and sorter plans ($560), and about $1,000 of upgrades: second levels of the cheap families, Staff Canteen, Dessert Trolley, the first Builder's Discount or Trade Account. |
| Day 20 | $3,990 | Order valve ($480), heated pass, dining belt ($500) and the third levels of the early families; the ticket assembler's $1,200 plans open on day 22 (4 stars). The $1,000+ sinks are still ahead. |


## 3. Every upgrade

Prices are per level. "Gates" lists the day, the best rating, the upgrade it
needs and the plans it needs; `-` means open from day 1.

### Kitchen

| Upgrade | Place | Prices | Gates | What it does, level by level |
|---|---|---|---|---|
| `sharp_knives` Sharp Knives |  | 60 / 150 / 330 | - | Chopping is 20% faster → Chopping is 40% faster → Chopping is 60% faster |
| `pro_scrubbers` Pro Scrubbers |  | 70 / 170 / 360 | - | Washing up is 20% faster → Washing up is 40% faster → Washing up is 60% faster |
| `comfy_shoes` Comfy Shoes |  | 80 / 200 / 450 | day 2 | You move 6% faster → You move 12% faster → You move 18% faster |
| `deep_racks` Deeper Racks |  | 90 / 210 / 420 | day 2 | Racks hold 4 more dishes → Racks hold 8 more dishes → Racks hold 12 more dishes |
| `hot_burners` Hotter Burners |  | 120 / 340 / 1100 | - | Food cooks 12% faster → Food cooks 24% faster → Food cooks 36% faster |
| `stand_mixer` Stand Mixer |  | 140 / 340 | day 3 | Whisking and blending is 25% faster → Whisking and blending is 50% faster |

### Service

| Upgrade | Place | Prices | Gates | What it does, level by level |
|---|---|---|---|---|
| `more_mugs` Four More Cups |  | 25 each | - | 4 more cups on your rack |
| `more_plates` Six More Plates |  | 40 each | - | 6 more plates on your rack |
| `door_snacks` Door Snacks |  | 60 / 150 / 320 | day 2 | Guests at the door wait 20% longer → Guests at the door wait 40% longer → Guests at the door wait 60% longer |
| `warm_welcome` Warm Welcome |  | 90 / 220 / 450 | - | Guests wait 10% longer → Guests wait 20% longer → Guests wait 30% longer |
| `smart_uniforms` Smart Uniforms |  | 100 / 260 / 560 | 1.5★ | Tips are 10% bigger → Tips are 20% bigger → Tips are 30% bigger |
| `quick_bills` Quick Bills |  | 150 / 350 | day 3, needs warm_welcome | Guests eat 8% faster → Guests eat 16% faster |
| `pad_software` Pad Software |  | 160 / 340 / 640 | plans bp_order_pad | Order pads are filled in 15% sooner; the order-pad tip penalty is 33% smaller → Order pads are filled in 30% sooner; the order-pad tip penalty is 66% smaller → Order pads are filled in 45% sooner; the order-pad tip penalty is 100% smaller |
| `dessert_trolley` Dessert Trolley |  | 180 / 400 / 800 | 2.0★ | 25% more guests want dessert → 50% more guests want dessert → 75% more guests want dessert |
| `neighbourhood_ads` Neighbourhood Ads |  | 220 / 560 / 1200 | day 6, 2.5★ | 6% more guests → 12% more guests → 18% more guests |
| `fine_china` Fine China |  | 280 / 680 / 1400 | day 8, 3.0★, needs smart_uniforms | Dishes sell for 5% more → Dishes sell for 10% more → Dishes sell for 15% more |

### Supply

| Upgrade | Place | Prices | Gates | What it does, level by level |
|---|---|---|---|---|
| `ice_packs` Ice Packs |  | 60 / 150 / 300 | - | Food spoils 15% slower → Food spoils 30% slower → Food spoils 45% slower |
| `courier_contract` Courier Contract |  | 80 / 200 | day 2 | The rush surcharge is 30% lower → The rush surcharge is 60% lower |
| `grow_lights` Grow Lights | space | 100 / 240 / 480 | day 2 | Plants grow 25% faster → Plants grow 50% faster → Plants grow 75% faster |
| `bigger_orders` Bigger Orders |  | 100 / 260 | day 4 | You can order 3 more crates of each food → You can order 6 more crates of each food |
| `ink_cartridges` Bulk Ink Cartridges | space | 110 / 260 / 520 | day 2 | The food printer costs 10% less → The food printer costs 20% less → The food printer costs 30% less |
| `market_pass` Market Pass | train | 120 / 280 / 560 | day 2 | Market stalls charge 8% less → Market stalls charge 16% less → Market stalls charge 24% less |
| `back_alley_route` Back-alley Route | street | 120 | day 2 | Traffic holds deliveries up 75% less |
| `fast_vans` Express Vans |  | 120 / 280 | day 3, needs courier_contract | Rush orders arrive 20% sooner → Rush orders arrive 40% sooner |
| `loyalty_card` Supplier Loyalty Card |  | 150 / 400 / 1100 | day 2 | Supplies cost 5% less → Supplies cost 10% less → Supplies cost 15% less |
| `supplier_hotline` Supplier Hotline |  | 160 / 420 | 2.0★ | Supplier deals a day: 1 more → Supplier deals a day: 2 more |

### Building

| Upgrade | Place | Prices | Gates | What it does, level by level |
|---|---|---|---|---|
| `big_bin_bags` Bigger Bin Bags |  | 40 / 90 / 180 | - | Bins hold 4 more → Bins hold 8 more → Bins hold 12 more |
| `pro_toolkit` Pro Toolkit |  | 70 / 180 | day 2 | Repairs are 30% faster → Repairs are 60% faster |
| `fire_safe_hoods` Fire-safe Hoods |  | 80 / 200 | day 2 | Fires spread 25% slower → Fires spread 50% slower |
| `wipe_clean_tables` Wipe-clean Tables |  | 90 / 220 | - | Guests make 15% less mess → Guests make 30% less mess |
| `battery_lamps` Battery Lamps | train | 140 | day 2 | Tunnels are 70% less dark |
| `mag_floor` Magnetic Floor Plates | space | 150 / 320 | day 2 | Things drift 65% less → Things drift 100% less |
| `sprung_bogies` Sprung Bogies | train | 160 / 340 | day 3 | Rough track rattles 60% less → Rough track rattles 100% less |
| `flare_shield` Flare Shielding | space | 170 / 360 | day 3 | Solar flares stop things 60% less → Solar flares stop things 100% less |
| `backup_generator` Backup Generator | street | 180 / 380 | day 3 | Power dips last 60% less → Power dips last 100% less |
| `friendly_landlord` Friendly Landlord |  | 200 / 520 / 1100 | day 6, 2.0★ | Rent is 15% lower → Rent is 30% lower → Rent is 45% lower |
| `interior_designer` Interior Designer |  | 220 / 520 / 1100 | day 5, 2.5★ | Decor works 20% harder → Decor works 40% harder → Decor works 60% harder |
| `trade_account` Trade Account |  | 260 / 620 / 1250 | day 6, 2.5★ | Equipment costs 5% less → Equipment costs 10% less → Equipment costs 15% less |
| `builders_discount` Builder's Discount |  | 300 / 720 / 1500 | day 5, 2.0★ | Building costs 8% less → Building costs 16% less → Building costs 24% less |

### Staff

| Upgrade | Place | Prices | Gates | What it does, level by level |
|---|---|---|---|---|
| `dish_gloves` Rubber Gloves |  | 70 / 170 | - | Dish hands work 15% faster → Dish hands work 30% faster |
| `busser_cart` Busser's Cart |  | 80 / 200 | day 2 | Bussers work 15% faster → Bussers work 30% faster |
| `stocker_trolley` Stocker's Trolley |  | 80 / 200 | day 2 | Stockers work 15% faster → Stockers work 30% faster |
| `waiters_notebook` Waiter's Notebook |  | 90 / 220 / 460 | day 3 | Waiters work 15% faster → Waiters work 30% faster → Waiters work 45% faster |
| `comfy_clogs` Comfy Clogs |  | 100 / 240 | day 3, needs staff_training | Staff walk 10% faster → Staff walk 20% faster |
| `staff_training` Staff Training |  | 120 / 300 / 1000 | day 2 | Staff work and walk 10% faster → Staff work and walk 20% faster → Staff work and walk 30% faster |
| `staff_canteen` Staff Canteen |  | 150 / 350 | 2.0★, needs staff_training | Wages are 10% lower → Wages are 20% lower |

### Machines

| Upgrade | Place | Prices | Gates | What it does, level by level |
|---|---|---|---|---|
| `wide_chutes` Wide Chutes |  | 70 / 160 | plans bp_hopper | Hoppers stack 2 more empty crates → Hoppers stack 4 more empty crates |
| `belt_gearbox` Belt Gearbox |  | 90 / 220 / 480 | plans bp_conveyor | Belts run 25% faster → Belts run 50% faster → Belts run 75% faster |
| `servo_motors` Servo Motors |  | 110 / 260 / 560 | plans bp_grabber | Grabber arms move 20% faster → Grabber arms move 40% faster → Grabber arms move 60% faster |
| `dispenser_wells` Deep Dispenser Wells |  | 120 / 260 / 520 | plans bp_dish_dispenser | Dispensers hold 6 more dishes → Dispensers hold 12 more dishes → Dispensers hold 18 more dishes |
| `heat_lamps` Brighter Heat Lamps |  | 140 / 320 / 640 | plans bp_heated_pass | The heated pass keeps food fresh 30% longer → The heated pass keeps food fresh 60% longer → The heated pass keeps food fresh 90% longer |
| `hardened_blades` Hardened Blades |  | 170 / 380 | plans bp_auto_chopper | Auto-choppers work 30% faster → Auto-choppers work 60% faster |
| `dining_gears` Dining Belt Gearbox |  | 200 / 480 / 1000 | plans bp_dining_belt | Dining belts run 20% faster → Dining belts run 40% faster → Dining belts run 60% faster |
| `valve_lookahead` Valve Look-ahead |  | 260 / 600 / 1200 | plans bp_order_valve | Order valves send 1 more ahead of the tickets → Order valves send 2 more ahead of the tickets → Order valves send 3 more ahead of the tickets |
| `assembler_gears` Assembler Gears |  | 300 / 700 / 1500 | plans bp_assembler | Assemblers work 25% faster → Assemblers work 50% faster → Assemblers work 75% faster |
| `ticket_board` Wider Ticket Board |  | 400 / 900 / 1800 | plans bp_ticket_assembler | Ticket assemblers look ahead 1 more → Ticket assemblers look ahead 2 more → Ticket assemblers look ahead 3 more |


## 4. Every plan, by branch

The Workshop shows one row of tiles for each branch, left to right in the
order they can be bought; an arrow joins two tiles when the second needs the
first. Branches: **moving** (belts and arms), **feeding** (hoppers,
dispensers), **deciding** (filters, sorters, valves), **making** (choppers,
stirrers, scoops, assemblers), **serving** (board, pass, pads, dining belt,
dish drop) and **place** (the parts one place has).

### Moving

| Plans | Place | Price | Day | Stars | Needs | Unlocks |
|---|---|---|---|---|---|---|
| `bp_conveyor` Conveyor Belt |  | $40 | 2 | none | none | conveyor |
| `bp_grabber` Grabber Arm |  | $90 | 2 | none | bp_conveyor | grabber |
| `bp_buffer_shelf` Buffer Shelf |  | $100 | 3 | 1.5 | bp_conveyor | buffer_shelf |
| `bp_splitter` Splitter |  | $150 | 4 | 2.0 | bp_conveyor | splitter |
| `bp_long_arm` Long Arm |  | $180 | 5 | 2.5 | bp_grabber | long_arm |
| `bp_belt_bridge` Belt Bridge |  | $260 | 7 | 3.0 | bp_splitter | belt_bridge |

### Feeding

| Plans | Place | Price | Day | Stars | Needs | Unlocks |
|---|---|---|---|---|---|---|
| `bp_hopper` Hopper |  | $70 | 2 | none | bp_conveyor | hopper |
| `bp_cold_hopper` Cold Hopper |  | $200 | 4 | 2.0 | bp_hopper | cold_hopper |
| `bp_dish_dispenser` Plate & Cup Dispensers |  | $140 | 5 | 2.0 | bp_hopper | plate_dispenser, cup_dispenser |

### Deciding

| Plans | Place | Price | Day | Stars | Needs | Unlocks |
|---|---|---|---|---|---|---|
| `bp_smart_arm` Smart Arm |  | $240 | 5 | 2.5 | bp_grabber | smart_arm |
| `bp_sorter` Sorter |  | $320 | 8 | 3.0 | bp_splitter, bp_smart_arm | sorter |
| `bp_order_valve` Order Valve |  | $480 | 12 | 3.5 | bp_assembler, bp_sorter | order_valve |

### Making

| Plans | Place | Price | Day | Stars | Needs | Unlocks |
|---|---|---|---|---|---|---|
| `bp_auto_chopper` Auto-Chopper |  | $160 | 3 | 1.5 | bp_grabber | auto_chopper |
| `bp_auto_stirrer` Auto-Stirrer |  | $120 | 4 | 2.0 | bp_grabber | auto_stirrer |
| `bp_scoop_arm` Scoop Arm |  | $160 | 4 | 2.0 | bp_grabber | scoop_arm |
| `bp_assembler` Assembler |  | $420 | 8 | 2.5 | bp_grabber, bp_dish_dispenser | assembler |
| `bp_ticket_assembler` Ticket Assembler |  | $1200 | 14 | 4.0 | bp_assembler, bp_order_valve | ticket_assembler |

### Serving

| Plans | Place | Price | Day | Stars | Needs | Unlocks |
|---|---|---|---|---|---|---|
| `bp_status_board` Table Board |  | $30 | 2 | none | none | status_board |
| `bp_dish_drop` Dish Drop |  | $130 | 3 | 1.5 | bp_conveyor | dish_drop |
| `bp_heated_pass` Heated Pass |  | $180 | 4 | 2.0 | bp_conveyor | heated_pass |
| `bp_order_pad` Order Pads |  | $220 | 5 | 2.5 | bp_status_board | order_pad |
| `bp_dining_belt` Dining Belt |  | $500 | 10 | 3.5 | bp_heated_pass, bp_splitter | dining_belt |

### Place

| Plans | Place | Price | Day | Stars | Needs | Unlocks |
|---|---|---|---|---|---|---|
| `bp_clockwork_arm` Clockwork Arm | street | $200 | 6 | 2.5 | bp_grabber | clockwork_arm |
| `bp_overhead_rail` Overhead Rail | train | $220 | 6 | 2.5 | bp_conveyor | overhead_rail |
| `bp_pneumatic_tube` Pneumatic Tubes | space | $260 | 6 | 2.5 | bp_conveyor | pneumatic_tube |
| `bp_tractor_pad` Tractor Pad | space | $280 | 9 | 3.0 | bp_grabber | tractor_pad |
| `bp_cellar_chute` Cellar Chute | street | $320 | 9 | 3.0 | bp_hopper | cellar_chute |
| `bp_larder_hopper` Ice-Box Larder | train | $320 | 9 | 3.0 | bp_hopper | larder_hopper |


The dependency chain, short form: belt -> hopper -> dispensers; belt -> arm ->
chopper, stirrer, scoop arm, long arm, smart arm; belt -> splitter -> bridge;
splitter + smart arm -> sorter; arm + dispensers -> assembler; assembler +
sorter -> order valve; assembler + valve -> ticket assembler; board -> pads;
belt -> dish drop, heated pass; heated pass + splitter -> dining belt. The
deepest chain (ticket assembler) is six plans long.

## 5. The career, day by day

The model (it is the one `tests/unlocks_test` plays):

* **Rating:** 1.0 stars on day 1, 1.5 on day 4, 2.0 on day 7, 2.5 on day 10,
  3.0 on day 14, 3.5 on day 18, 3.8 on day 20, 4.0 on day 22, 4.5 on day 29.
* **Takings** after ingredients and wages, before rent (two players, diner):
  $100 on day 1 rising to $580 on day 20 ($780 on day 30). These are the
  `PROGRESSION.md` numbers read as profit: about $110 a day early and $500
  late, with rent a quarter of that.
* **Rent** every third day, $80 plus $50 for each room built (one room per
  four days assumed), and the **milestone rewards** ($100 at 1.5 stars, $150 at
  2, $200 at 2.5, $300 at 3, $400 at 3.5, $500 at 4; $150 on day 7, $300 on
  day 14).
* **Half** of what is left goes to upgrades and plans (`SHARE`); the other half
  is rooms, machine parts, menu dishes and staff. Day 1 also puts half the
  $250 starting money in.
* **The buyer** saves up: each evening it buys the dearest thing it can afford
  that costs at least a quarter of that evening's budget and at most 85% of its
  cash. "Something to save for" is anything open today or tomorrow (an
  upgrade, plans, or a room) that it cannot afford yet but could within about
  ten evenings.

Evening by evening (this is what the test prints):

| Day | Best rating | Set aside tonight | Cash | Open | Bought | The nearest thing to save for |
|---|---|---|---|---|---|---|
| 1 | 1.00 | $175 | $175 | 10 | Hotter Burners | Sidewalk Patio $300 |
| 2 | 1.15 | $60 | $115 | 23 | Deeper Racks | Back-alley Route $120 |
| 3 | 1.30 | $35 | $60 | 26 | Bigger Bin Bags | Pro Scrubbers $70 |
| 4 | 1.50 | $137 | $157 | 28 | Back-alley Route | Backup Generator $180 |
| 5 | 1.65 | $107 | $145 | 27 | Staff Training | Supplier Loyalty Card $150 |
| 6 | 1.80 | $60 | $85 | 28 | Rubber Gloves | Bigger Bin Bags $90 |
| 7 | 2.00 | $295 | $310 | 33 | Deeper Racks, Busser's Cart | Hotter Burners $340 |
| 8 | 2.15 | $160 | $180 | 33 | Supplier Loyalty Card | Busser's Cart $200 |
| 9 | 2.30 | $85 | $115 | 33 | Bigger Bin Bags | Stand Mixer $140 |
| 10 | 2.50 | $290 | $315 | 36 | Trade Account | Hotter Burners $340 |
| 11 | 2.60 | $200 | $255 | 36 | Busser's Cart | Builder's Discount $300 |
| 12 | 2.75 | $95 | $150 | 35 | Bigger Orders, Six More Plates | Supplier Hotline $160 |
| 13 | 2.90 | $220 | $230 | 35 | Backup Generator | Bigger Orders $260 |
| 14 | 3.00 | $530 | $580 | 35 | Deeper Racks | Trade Account $620 |
| 15 | 3.10 | $125 | $285 | 34 | Interior Designer, Six More Plates | Builder's Discount $300 |
| 16 | 3.25 | $250 | $275 | 34 | Neighbourhood Ads | Builder's Discount $300 |
| 17 | 3.40 | $260 | $315 | 34 | Bigger Orders | Hotter Burners $340 |
| 18 | 3.50 | $330 | $385 | 33 | Builder's Discount | Supplier Loyalty Card $400 |
| 19 | 3.65 | $280 | $365 | 33 | Staff Training | Backup Generator $380 |
| 20 | 3.80 | $290 | $355 | 33 | Friendly Landlord, Comfy Clogs | Backup Generator $380 |

And a crew that wants machines, buying plans down a fixed list as soon as each
opens and is affordable (belt, hopper, arm, chopper, splitter, dispensers,
assembler, smart arm, sorter, valve, heated pass, dining belt, ticket
assembler):

`conveyor d2`, `hopper d2`, `grabber d2`, `auto_chopper d4`, `splitter d7`, `dish_dispenser d7`, `assembler d10`, `smart_arm d10`, `sorter d14`, `order_valve d18`, `heated_pass d18`, `dining_belt d18`, `ticket_assembler d22`

What the test holds to:

* every evening of days 1 to 20 in every place (and 21 to 30 on Main Street)
  has at least one worthwhile thing affordable and at least one better thing
  to save for;
* belt, hopper and arm plans by day 3 for a machine-minded crew (they open on
  day 2, cost $200 together, and need no rating);
* assembler plans are a mid-game goal (2.5 stars, day 8, $420: about day 10),
  the dining belt and the ticket assembler are late goals (3.5 stars and 4
  stars, $500 and $1,200: days 18 and 22), place-only plans open from 2.5
  stars;
* a crew stuck at 1.5 stars on 55% of the money never goes two evenings with
  nothing to buy;
* 28 upgrade levels of $500 or more have their gates open by day 20, at least
  ten levels cost $1,000 or more (in all six families), and buying every general
  level ($45,110) costs eleven times what a crew sets aside by day 20 ($3,990):
  late money always has somewhere to go.

## 6. Where late money goes (the sinks)

Levels of $1,000 or more: Hotter Burners 3 ($1,100), Supplier Loyalty Card 3
($1,100), Staff Training 3 ($1,000), Neighbourhood Ads 3 ($1,200), Fine China
3 ($1,400), Friendly Landlord 3 ($1,100), Interior Designer 3 ($1,100),
Builder's Discount 3 ($1,500), Trade Account 3 ($1,250), Dining Belt Gearbox 3
($1,000), Valve Look-ahead 3 ($1,200), Assembler Gears 3 ($1,500), Wider Ticket
Board 3 ($1,800), and the ticket assembler's plans ($1,200). They are real
money for what they do: most pay back only for a restaurant that already runs
well (more guests, dearer dishes, lower rent on a big building), which is the
point of a sink. Rooms ($300 to $1,500 each, up to $4,300 per place) and the
parts themselves ($650 for a ticket assembler) come on top.

## 7. Least sure

These come from reasoning, not play. In rough order of doubt:

1. **The share of takings that goes on upgrades (50%).** If real crews spend
   closer to a third, every price here is about 50% too high for its day.
2. **Takings by day.** $100 on day 1 rising to $580 on day 20 is
   `PROGRESSION.md` read as profit. If real profit is lower, the first week's
   $60 to $150 prices and the whole $500 to $1,800 tail move with it.
3. **The rating climb** (3 stars on day 14). Star gates assume it. A crew that
   climbs faster has the assembler by day 7; slower and a 3-star gate is week
   four.
4. **Whether the percentage effects are worth their price.** The machine
   upgrades ($300 to $1,800) are priced as sinks, not as returns: Wider Ticket
   Board and Valve Look-ahead are small gains until a kitchen is built around
   them. Landlord, Builder's Discount and Trade Account only pay back for a
   crew that keeps building.
5. **Neighbourhood Ads** (+6% guests a level): guests are capped by seats, so
   it does nothing in a full room. Intended: it is what you buy after more
   tables.
6. **Place-only plans at 2.5 to 3 stars** ($200 to $320). They are the places'
   identity parts; if the hazards bite harder than expected, these should open
   earlier.
7. **Rent-day evenings for a struggling crew.** At 55% takings, day 3's rent
   ($80) eats the whole evening; the test only demands no two such evenings
   in a row.
8. **Train and station first goals.** The dining car and the observation deck
   now open on day 2 ($600 and $550) so there is something to save for on the
   first evening; if that is too much too early, give them a cheaper first
   room.

## 8. Adding to the tree

See `docs/dev/STATS.md` ("Adding an upgrade", "Adding a blueprint"). Checklist
the test enforces: a plain-words entry in `Stats.WORDS`, a row in the STATS
table, a real number read somewhere under `scripts/`, a price per level that
never goes down, a place only if the thing is only there, a plan on a branch
(`"branch"` in the seed options), and a day or star gate that follows section
5. Run `tools/dev/gd.sh test unlocks_test`.
