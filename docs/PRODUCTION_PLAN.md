# Production plan: from v0.7.0 to a game worth selling

This plan follows from [PRODUCTION_AUDIT.md](PRODUCTION_AUDIT.md). Read the
audit first for the evidence; this document is what to do about it.

No plan can promise sales. What a plan can do is remove the reasons people
refund or leave bad reviews, make the first hour good enough that players
tell friends, and get the game in front of enough people before launch to
know whether they want it. That is how this one is built.

---

## The product in one paragraph

**Mise en Chaos is the co-op restaurant game where the building is the
puzzle.** Other games in the genre are about cooking fast. This one is about
running the whole operation: stock arrives as crates you have to carry,
cold food spoils, plates run out, and the restaurant you lay out and
automate decides whether tomorrow is easier or harder. You take that
restaurant on tour from a street corner to a train to a space station.

Everything in the plan is judged against that sentence. If a feature doesn't
make the building-and-logistics game deeper, or make the first hour better,
it waits.

**Who it's for:** groups of 2–4 friends who play co-op games together on PC,
and solo players who like management games. Both must work; today neither is
tuned (see audit, "No scaling by player count").

---

## Decisions I need from you

These change the plan, the cost or the calendar, and they're yours to make.

1. **Early Access or straight to 1.0?** Early Access means selling at
   milestone 4 below and finishing in public. I recommend it: this game
   needs many hours of other people's play to balance, and a co-op builder
   suits it. The cost is that first impressions are formed on an unfinished
   game.
2. **Art: keep the code-built look, or bring in an artist?** The current
   look is consistent and readable but reads as a prototype up close. I
   recommend a middle path: keep buildings code-built (they change shape
   when you expand), and pay for characters, animation, key art and a UI
   polish pass.
3. **Audio budget.** Every sound and all music is a synthesized placeholder.
   A shipped game needs a composer and a sound pass. This is money, not code.
4. **Online through Steam.** Proper online co-op (invites, no port
   forwarding) means integrating Steam's networking. This ties the online
   mode to Steam. I recommend it; LAN and direct-IP stay as a fallback.
5. **Languages at launch.** English only is cheapest. Each extra language
   costs translation plus testing, and the two display fonts don't cover
   Chinese, Japanese or Korean.
6. **The name.** "Mise en Chaos" is a good pun for people who know *mise en
   place* and unclear to everyone else. Before spending on a store page, do
   a trademark and Steam-name search and test the name on a few strangers.

---

## Milestones

Each milestone has a goal, the work, and an exit test. Don't start the next
one until the exit test passes. Sizes are my estimates for focused work at
the pace we've had so far: **S** = days, **M** = 1–2 weeks, **L** = 3–6
weeks, **XL** = two months or more. Art, audio and playtest waits are extra
calendar time.

### Milestone 0 — Stop the bleeding (M)

**Goal:** nothing in the build can destroy a player's progress or be abused
by a stranger. Do this before anyone outside plays.

- Saves: write to a temporary file and rename; keep a backup; if a save
  can't be read, say so instead of silently starting a new game.
- Saves: remember the phase. Today every load restarts that day's morning,
  so quitting during service replays the day with the money kept.
- Remove the debug panel from release builds; make it host-only in
  development.
- Validate every network request on the host: argument checks, amount
  limits, phase checks; only the host may end a tour or overwrite the save.
  This fixes the negative rush-order exploit.
- Let a gamepad be player one, and let a joining client use a gamepad.
- Refuse a connection when host and client builds differ, with a message.
- Fix our own docs: the README advertises a Dish Room that no location sells.

**Exit test:** a corrupted save shows an error and offers the backup; a
controller-only player can start, play and quit; the automated suites still
pass plus new tests for each item above.

### Milestone 1 — Prove the first hour (L)

**Goal:** strangers can pick it up without help and want to keep playing.
This is the most important milestone; if it fails, more content won't help.

- **A guided first day** that teaches the loop by doing: carry a crate,
  stock the fridge, cook, plate, serve, wash. Replace the twelve timed
  pop-ups, which vanish after nine seconds. Add a tips log.
- **Scale the day to the crew.** Guest numbers ignore player count today:
  six players have nothing to do on day one and a solo player is swamped by
  about day seven. Scale demand and patience by players.
- **Game feel pass:** stronger feedback on every action (pick up, chop,
  serve, pay), fires and failures that are impossible to miss, a results
  screen that celebrates instead of listing numbers.
- **Co-op verbs:** pass or toss items between players, and a ping. These are
  the things that make co-op funny on a stream.
- **A reason to play tomorrow:** give Career mode goals (see milestone 2),
  but ship the first two or three here so testers feel direction.

**Exit test:** ten people who have never seen the game (at least two solo,
at least two groups) play the first hour with nobody explaining anything.
Record them. Pass = eight finish day two unaided and six ask to keep going.
Write down every place they got stuck; fix; repeat with new people.

### Milestone 2 — Depth: make hours 2 to 20 exist (XL)

**Goal:** the building-and-logistics promise is real, and there is always
something new to work toward.

- **Menus that grow.** Today each restaurant has three or four dishes
  forever. Target at least ten per restaurant, unlocked over days and
  through choices, with starters, mains and desserts as courses.
- **Finish automation.** No dish can be fully automated today: nothing can
  plate to order or carry food to a table. Add the missing pieces (a filter
  for grabbers, an auto-plater, a serving pass, dish-return belts) and a
  test kitchen for trying layouts without guests.
- **A Career with shape:** milestones (star ratings, a critic's visit, a
  landlord's rent that rises), real risk (debt has consequences), and an
  ending per restaurant that unlocks the next thing.
- **Things worth buying late.** Cash piles up after about day twelve; only
  two upgrades exist. Add upgrade tiers, late expansions for the train and
  station (they have one and two against Main Street's five), and staff
  with skills.
- **Progress that outlives a restaurant:** unlocks, cosmetics and a profile,
  so finishing a run gives something.
- **Variety between runs:** more than one layout per place, real randomness
  (today a run is fully determined by the restaurant's name), and a longer
  or endless Tour that reaches the busy late game.
- **Balance the four restaurants.** The coffee shop earns about half as
  much per dish for the same work.

**Exit test:** a tester's twentieth hour still shows them something new;
a fully automated dish line is possible and satisfying to build; two
playthroughs of the same restaurant feel different.

### Milestone 3 — Online and platform (L)

**Goal:** playing with a friend takes one click, and the game behaves like
a proper PC release.

- Steam lobbies and invites; no IP addresses or port forwarding.
- Make a 150 ms connection feel fine: act on a button press locally and
  confirm with the host, instead of waiting for the reply.
- Reconnect after a drop; clear messages when the host leaves; autosave
  more often than once a morning.
- Settings players expect: resolution and display mode, quality presets,
  V-sync and frame cap, key and controller rebinding, text size.
- Accessibility: a second cue besides colour for tables and the cooking
  ring, a toggle instead of hold, reduced shake and flash.
- Steam Deck: readable text at 1280×800 and a steady frame rate. This needs
  graphics quality options; today the heaviest settings are always on.
- Prepare for translation: move every piece of text into translation
  tables, even if launch is English only. Retrofitting later costs more.
- Build pipeline: automatic builds and test runs on every change.

**Exit test:** two people on different home networks join through a Steam
invite and play a full day with no instructions; the game runs at a steady
30+ frames per second on a Steam Deck; every menu works on a controller.

### Milestone 4 — Finish: art, sound, polish (XL, mostly other people's time)

**Goal:** screenshots and a trailer that sell the game on sight.

- Character models and animation with personality; expressive guests.
- Final music and sound.
- Lighting, particles and weather per place; a living street, a moving
  landscape past the train, traffic around the station.
- UI polish, an icon, a logo, a credits and licences screen.
- A store page: capsule art, trailer, five screenshots that each show a
  different promise.

**Exit test:** show the trailer to people who don't know the game; they can
say what it is and how it differs from other cooking games.

### Milestone 5 — Demo and audience (M, overlaps 3 and 4)

**Goal:** know before launch whether people want it.

- Put the Steam page up as soon as there is a trailer. Wishlists gathered
  before launch are the best early signal available.
- A free demo: the guided first day plus two more days of one restaurant.
- Enter a Steam Next Fest with the demo; send keys to co-op streamers.
- A public playtest group (Discord or Steam Playtest) feeding milestone 2's
  balancing.

**Exit test:** a wishlist target you set after researching comparable
releases (I have not done that research; see "Not covered" below).

### Milestone 6 — Launch and after (L)

- Achievements, cloud saves, rich presence.
- A two-week release-candidate period with only bug fixes.
- A day-one patch plan and a public roadmap of the first three updates.

---

## What the project needs that it doesn't have

| Need | Why | When |
|---|---|---|
| Playtesters who aren't us | Nobody outside has played it; every claim about fun is untested | Milestone 1 |
| An artist (characters, animation, key art) | Close-ups read as prototype; a store page needs art | Milestone 4, book earlier |
| A composer / sound designer | All audio is synthesized placeholder | Milestone 4 |
| Real hardware | No test has run on a real GPU, a Steam Deck or a gamepad | Milestone 0 onward |
| A Steam developer account and app | Needed for online, demo and page | Before milestone 3 |
| A second machine or person for online tests | Online tests so far are two programs on one computer | Milestone 3 |

---

## Biggest risks

1. **The fun is unproven.** Every test so far is automated. Mitigation:
   milestone 1's exit test, before investing in content.
2. **The hook isn't in the game yet.** The pitch is building and
   automation; today automation can't finish a dish and everything unlocks
   by day four. Mitigation: milestone 2 is the largest for this reason.
3. **Crowded genre.** Players will compare it with the best-known cooking
   co-op games within a minute. Mitigation: lead with what the others
   don't have (logistics, the three places, the Tour, the Paper), never
   with cooking.
4. **Everything is made in code.** Art, UI and even new ingredients need a
   programmer, which makes outside artists slower. Mitigation: before
   milestone 4, add a path for authored models and UI scenes.
5. **Scope.** This plan is large. Mitigation: Early Access after milestone
   4 with milestone 2 partly done, and a published roadmap.

---

## A rough calendar

With one developer working as we have been, plus a contracted artist and
composer: milestones 0–1 take about two months, 2–3 about four to six, 4–5
overlap those and add two to three. That puts an Early Access launch around
**eight to eleven months** out and a 1.0 some months after. Treat these as
low-confidence estimates: the playtest loop in milestone 1 and outside
contractors set the real pace.

---

## The next two weeks

1. Milestone 0 in full (the list above), with tests.
2. Player-count scaling and gamepad-as-player-one, so the build is fit to
   hand to someone.
3. Recruit the first five outside testers and record their first hour.
4. You: answer the six decisions above, and open a Steam developer account.

---

## Not covered by this plan

- **Market research.** I did not research competitor sales, pricing or
  wishlist benchmarks. Do this before setting a price or a wishlist target.
- **Legal.** Company setup, the name's trademark status, contractor
  agreements, store agreements.
- **Consoles.** Possible later; Godot console ports go through third-party
  porting houses and add cost. Not planned before a PC launch.
- **Budget.** Costs for art, audio and translation depend on the choices in
  "Decisions I need from you".
