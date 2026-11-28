# Progression: every formula and constant

How busy a day is, how the game eases off a struggling crew, milestones,
rent, failing, the ending, the profile, run seeds and the Franchise Tour.
Everything here can be tuned by changing a constant; the file and constant
name are given for each. **All starting numbers were chosen by reasoning from
the formulas, not by playing** (see "For the balance package" at the end).

Code: `scripts/systems/career.gd` (class `Career`, node
`GameWorld/Systems/Career`), `scripts/systems/profile.gd` (autoload
`Profile`), `scripts/systems/tour.gd`, `scripts/systems/customer_manager.gd`
(`expected_groups`, `seat_cap`, `planned_groups`), `scripts/systems/day_manager.gd`.
Tests: `tests/progress_test.gd`.

---

## 1. Guests per day

```
demand_day = day + (tour leg × Tour.DAYS)                 # Career.demand_day
growth     = min(1 + GROWTH_PER_DAY × (demand_day − 1), growth_cap(crew))
growth_cap = GROWTH_CAP_SOLO + GROWTH_CAP_PER_PLAYER × (crew − 1)
wanted     = round(base_groups × growth × (0.75 + 0.13 × rating)
                   × location.demand × Difficulty "groups" × stat guests)   # ≥ MIN_GROUPS
           × today's story (groups_mult), then ≥ 2
planned    = min(wanted, seat_cap)                         # bookings come on top
seat_cap   = floor(table clusters × format.service_seconds / SEAT_TURN_SECONDS)
```

| Constant (`Career`) | Value | Meaning |
|---|---|---|
| `CREW_GUESTS` | 0.70, 1.00, 1.28, 1.50, 1.68, 1.85 | `guests` multiplier for 1..6 players (stats source `crew`) |
| `CREW_PATIENCE` | 1.25, 1.10, 1.00, 0.95, 0.92, 0.90 | `patience` multiplier for 1..6 players (stats source `crew`) |
| `GROWTH_PER_DAY` | 0.16 | demand added per day |
| `GROWTH_CAP_SOLO` | 1.7 | growth ceiling for one player |
| `GROWTH_CAP_PER_PLAYER` | 0.18 | ceiling added per extra player (six: 2.6, the old fixed cap) |
| `MIN_GROUPS` | 3 | fewest groups any day |
| `SEAT_TURN_SECONDS` | 100 | seconds of service a table cluster needs per group (seat, order, cook, eat, pay, clear) |

`base_groups` is per restaurant type (diner 8, coffee shop 11, pizza 8, bar
9); Difficulty `groups` is 0.7 / 0.85 / 1.0. The `guests` stat multiplies in
the crew share, any easing, and anything else that adds guests later (an
advertising upgrade, say).

**Who counts as the crew.** Every player in the restaurant (local and
online), counted when the morning starts. Players who join or leave during
morning prep re-plan the day (guests, goals, forecast), until the first
guests arrive. After that nothing changes until the next morning: guests are
never taken away mid-service. The day's end re-plans the forecast for
whoever is there then.

**Why these numbers.** A table of guests orders about three dishes. A solo
cook doing everything (orders, cooking, plating, serving, washing, stock)
manages perhaps 1.5–2 dishes a minute at first and about 3.5 with practice
and upgrades; a 7-minute service is about 20 dishes, so 4 groups on day one
and at most ~9 later. Six players can make far more but trip over each
other, so the share grows slower than the head count, and their guests are
a little less patient so everyone stays busy.

Diner on Main Street, Normal, the rating climbing 1★ → 3★ over two weeks:

| Players | Day 1 | 2 | 3 | 4 | 5 | 6 | 7 | 10 | 14 |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 4 | 5 | 6 | 7 | 7 | 8 | 8 | 9 | 9 |
| 2 | 6 | 7 | 8 | 9 | 11 | 12 | 13 | 14 | 15 |
| 4 | 9 | 11 | 12 | 14 | **16** | 16 | 16 | 16 | 16 |
| 6 | 11 | 13 | 15 | **16** | 16 | 16 | 16 | 16 | 16 |

Bold: the starting dining room (4 table clusters: 16 groups) is the limit;
the wanted number keeps rising (six players would bring 37 on day 14). The
forecast says so ("Only 4 tables: 16 groups can be seated (24 wanted to
come). More tables, more guests."), which is the push to build dining space.
Day one for every crew size fits the starting room: diner/pizza 4–11, bar
5–12, coffee shop 6–15 groups.

**Patience** for guests is `archetype × Difficulty patience × (1 + decor) ×
stat patience`; the stat includes `CREW_PATIENCE` and easing.

## 2. A way back (the comeback rule)

Judged at the end of every day (Career and Tour), for tomorrow:

- **Struggling** if the rating fell by `STRUGGLE_REP_DROP` (0.25★) or more,
  or at least `STRUGGLE_MIN_LOST` (2) tables walked out and they were at least
  `STRUGGLE_WALKOUT_SHARE` (35%) of the tables that came.
- Struggling raises the easing level by one (max 2); a day that isn't
  struggling lowers it by one.
- Easing (`Career.EASE`, stats source `comeback`):

| Level | `guests` | `patience` | `rep_loss` (walkouts and unhappy guests) |
|---|---|---|---|
| 1 | ×0.8 | ×1.15 | ×0.8 |
| 2 | ×0.65 | ×1.3 | ×0.65 |

- **Bouncing back:** on an eased day, if tables were served, at most
  `BOUNCE_MAX_LOST` (1) walked out and happiness averaged `BOUNCE_MIN_SAT`
  (60%) or better, the crew earns `BOUNCE_REP` (+0.15★) that night (and the
  Heart Pin the first time).
- Walkouts still matter on an eased day: they still cost stars (80% or 65%
  of the usual), the sale, the streak and the goal.
- The player is told: the results ("Tomorrow is an easy day: 20% fewer
  guests, 35% more patient (3 of 4 tables walked out). Serve them well for
  +0.15★."), and the morning forecast says the same.

## 3. Milestones

Each fires once per restaurant (Career mode only), the moment it's reached
(star ones mid-service), pays its reward at once, unlocks a cosmetic and is
celebrated on every screen (`MilestonePopup`). Star milestones compare the
current rating; `Career.stars_reached()` is the best rating so far (what
unlock gates should use).

| Id | When | Title | Reward | Unlocks |
|---|---|---|---|---|
| `stars_1_5` | 1.5★ | Rising Star | $100 | Diner Cap |
| `stars_2` | 2★ | Two Stars | $150 | Tomato Apron, **bronze medal** |
| `stars_2_5` | 2.5★ | Local Favourite | $200 | Bandana |
| `stars_3` | 3★ | Three Stars | $300 | Sky Apron |
| `stars_3_5` | 3.5★ | Talk of the Town | $400 | Beret, **silver medal** |
| `stars_4` | 4★ | Four Stars | $500 | Striped Apron |
| `stars_4_5` | 4.5★ | Destination Dining | $650 | Chef's Toque |
| `stars_5` | 4.95★ | Five Stars | $800 | Star Pin; books the Grand Review |
| `day_7` | end of day 7 | First Week | $150 | Mint Apron |
| `day_14` | end of day 14 | Two Weeks Strong | $300 | Paper Hat |
| `day_30` | end of day 30 | A Month of Service | $500 | Calendar Pin |
| `served_100` | 100 guests | 100 Guests | $100 | — |
| `served_500` | 500 guests | 500 Guests | $250 | Denim Apron |
| `served_1000` | 1,000 guests | 1,000 Guests | $400 | Tall Toque |
| `legendary` | the Grand Review passed | Legendary! | $1,500 | Golden Crown, **gold medal** |

## 4. Rent (Career only)

```
rent = RENT_BASE + RENT_PER_EXPANSION × rooms built      # Career.rent_amount
due at the end of every RENT_EVERY-th day (3, 6, 9, ...)
```

`RENT_BASE` $80, `RENT_PER_EXPANSION` $50, `RENT_EVERY` 3. It's charged like
wages (it can put you in debt) and shown on the forecast ("Rent $80 due
tonight" / "Next rent: $130 on day 6") and the results. At $27–110 a day it
takes roughly a quarter of an ordinary day's profit.

## 5. Failing, recoverably (Career only)

From day `TROUBLE_FROM_DAY` (2), a day that ends with money below
`DEBT_LIMIT` (−$300) or the rating at or below `ZERO_RATING` (0.25★) is a
day in trouble; any other day resets the count.

| Days in trouble in a row | What happens |
|---|---|
| 1, 2 | A warning from the bank: what's wrong and how many days are left |
| 3 (`FINAL_NOTICE_AT`) | **Final notice.** The bank offers its loan (once per restaurant) |
| 4 (`CLOSE_AT`) | **Closed.** No evening; "Try today again" or "Close the restaurant" |

- **The loan:** `LOAN_CASH` +$600 now, the rating lifted to `LOAN_RATING`
  (0.8★) if lower, the trouble count cleared; repaid `LOAN_PER_DAY` $80 a
  night for `LOAN_DAYS` (10) nights ($800 in all). Request `career_loan`.
- **Retry:** at closure this morning's save is copied to `<slot>_retry`;
  "Try today again" (request `career_retry`) puts it back and reopens it, so
  the day replays from its morning, still on its final notice.
- **Accept:** (request `career_close`) the profile counts a closure and
  keeps the restaurant's record; the save and its retry copy are deleted.

## 6. The ending: the Grand Review (Career only)

- Reaching `REVIEW_AT` (4.95★) books it for the next day (again on any later
  night at 4.95★ after a failed one, but not the same night).
- Review day replaces the Morning Paper: reviews count double
  (`rep_mult` 2), `REVIEW_GUESTS` ×1.2 guests, `REVIEW_CRITICS` (3) critics
  booked through the day.
- Passed if tables were served, at most `REVIEW_MAX_LOST` (1) walked out,
  happiness averaged `REVIEW_MIN_SAT` (75%) and the rating ended at
  `REVIEW_MIN_REP` (4.5★) or more. The restaurant becomes **legendary**: the
  `legendary` milestone, a full-screen celebration, the gold medal; play
  continues as normal afterwards.

## 7. Profile (`user://profile.json`)

- Version 1, written atomically (temp file → read back → previous file kept
  as `profile.bak.json` → rename). A damaged file is kept aside as
  `profile.damaged-<time>.json`; the backup, or a fresh profile, is used.
- **Medals** per `place/type` (`main_street/diner` ...): bronze at
  `BRONZE_STARS` (2★), silver at `SILVER_STARS` (3.5★), gold when legendary.
  They only go up. Tour legs earn bronze and silver too.
- **Lifetime:** days, guests, money taken, restaurants opened, best rating,
  milestones, legendary restaurants, closures, tours; best Tour score and
  places reached. The best Tour score moved here from the settings file
  (migrated on first load).
- **Restaurants:** the latest 30, with best rating, days, guests and
  outcome (open, closed, legendary).
- **Cosmetics** (`Profile.COSMETICS`): hats, aprons, badges with names, how
  each is earned and a colour hint. Medals also unlock: any bronze → Bronze
  Pin; silver → Silver Pin, Silver Apron; gold → Gold Pin, Midnight Apron;
  gold in three places → Gold Apron; Tour complete → Captain's Cap.
- Each machine keeps its own profile and updates it from what it sees
  (results and milestone moments), so online guests progress too.

## 8. Run seeds

One random seed per restaurant (`Career.run_seed`, 100000–999999, or typed on
the new-game screen: digits as they are, a word is hashed). Saved in the
Career section and the save's metadata (`meta.seed`); a Tour keeps one seed
for all its places. `Career.rng(world, purpose, day)` gives the stream for:
`paper` (stories), `goals`, `guests` (the schedule), `events` (the event
manager's draw, through the global stream seeded each morning), and the
supplier's deals (`BuildManager.roll_deals`). The restaurant's name no longer
affects any of them. Older saves without a seed get one from their name.

Difficulty is per restaurant: `GameWorld.difficulty_started` (chosen on the
new-game screen, default: the setting), saved in the metadata; the setting
only picks the default for the next new restaurant.

## 9. Franchise Tour

| Constant (`Tour`) | Value |
|---|---|
| `DAYS` | 4 per place |
| `TARGETS` | 1.5★, 2.1★, 2.7★ (was 1.5 / 2.0 / 2.5) |
| `LOOP_STEP` | +0.3★ per endless place, up to `LOOP_MAX_TARGET` 4.8★ |
| `FRANCHISE_BONUS` | $300 × places reached (up to 3) |
| `SCORE_PER_STAR` | score = takings + 250 × rating × places reached |

Demand continues across places (`demand_day`), so the second place opens as
busy as day 5 and the third as day 9. After the third place: "Keep touring"
(request `tour_loop`) starts the endless tour at Main Street again (leg 4,
goal 3.0★, demand day 13 ...), each passed place moving on, until a goal is
missed; or "Finish the run". One Strike works throughout.

## 10. For the balance package (unverified starting numbers)

All of these come from reasoning, not play. The ones most worth testing:

1. `CREW_GUESTS[0]` 0.70 and `GROWTH_CAP_SOLO` 1.7: is a solo day 6–14 at 8–9
   groups doable without staff? If not, lower the cap first.
2. `SEAT_TURN_SECONDS` 100: measure a real table turn; it sets every cap.
3. `CREW_PATIENCE` for 5–6 players (0.92, 0.90).
4. `STRUGGLE_*` and `EASE`: does a crew that collapsed recover in 1–2 days,
   and does it feel patronising?
5. Rent $80 + $50 per room against real profits; `DEBT_LIMIT` −$300.
6. Tour `TARGETS` with demand carrying over.
7. Milestone rewards against late-game prices.
