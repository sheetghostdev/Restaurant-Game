# Follow-ups collected from hand-backs (coordinator log)
- [F4] rep_calls not saved: reloading a morning re-rolls deals (from F1)
- [F3] unseeded randf in interaction_system._check_stack makes "pile of 10 dirty plates topples" test flaky (from F1)
- [UI/V3] hide "Save game" for clients; pause menu shows "Game saved" after host refuses (from F2)
- [UI/V3] results screen Tour buttons should say "waiting for the host" on clients (from F2)
- [F3/N2] re-tune Net.move_speed_limit / Net.move_burst for the dash (from F2)
- [N2] extra-player device overwritten on next state update (from F2)
- [N2] only request errors are targeted; button-interaction errors still broadcast (from F2)
- [Q2] net_three_test flaked once under CPU load ("client B's walk wasn't seen"): wait on condition, not fixed time
- [V2/others] read Settings.reduce_flashing(), colorblind_assist(), pause_on_focus_loss() (from F5)
- [V3] title-menu backdrop camera hardcodes DoF, ignores tilt-shift setting (from F5)
- [F1 gap] start_host ignores _launch() bool when save fails to load (from F1)
- [docs] ARCHITECTURE.md not updated for save format v2 (from F1)
- [R1] Godot 4.3 parse check not run by F1/F2 (blocked); coordinator to run
- [N2] _c_buttons should carry p.press_target_id; request_extra_player -> add_remote_player(from, name); release_player(id) -> check owner then p.leave_game() (from F3)
- [N2] clients get no rumble for serve/walkout; refused online join stays queued for that device (from F3)
- [G0 in progress] settings scroll fit, load all keys, player_speed stat, net speed limits, rep_calls saved, seeded stack RNG, hud glyph, docs
## After wave 1 merges (P1, A1 in)
- [U1/F4] star unlock gates should compare world.career.stars_reached(), not current rating (from P1)
- [V1 launched] draw cosmetics from Profile.choices(player_index) (from P1)
- [V3] label difficulty setting "for new restaurants", show setting_level() (from P1)
- [V3] main menu slot detail: endless tours read "leg 4 of 3" (from P1)
- [B1] P1 numbers reasoned not played: check solo ceiling and 100 s table turn first
- [N2/F3] players leaving rely on player count; F3 never emits player_left (from P1)
- [N2] online guests' profiles update from what their screen shows; closures count only on host (from P1)
- [L1] draw hatches natively in restaurant_builder; remove a hatch when its wall is knocked through (from A1)
- [A2] machines don't serve guests yet; tables off limits (from A1)
- [V3/R1] machine lamps rely on colour + words; no shape cue for colour-blind (from A1)
- [N2/Q2] machine clients not tested over the network (from A1)
- [G1 in progress] High preset renders whole scene blurred (introduced by F5); rendered regression check
- [Q2] --win=1280x800 flag does not resize the xvfb window: fix the tool so small-screen fit can be shot
## After L1 and N2 merges
- [V3] style the hazard countdown line in the HUD (from L1)
- [S1] no hazard sounds yet; L1 reused horn/ring/breakdown (from L1)
- [V2] train overview shows people small (59 m long); tunnel dims with a flat overlay not real lighting (from L1)
- [B1] hazard frequencies are first guesses (from L1)
- [A2/Q2] plain counters left in the middle of a grown kitchen stay until moved (from L1)
- [Q2/F3] toss and ping aren't predicted on clients; toss still planned by host (from N2)
- [OWNER] All Steam code untested; GodotSteam function names unverified (docs/STEAM_SETUP.md lists every call)
- [OWNER] LAN across two machines, real latency, physical gamepad untested
- [V3] in-game "people" box in pause menu never seen in a screenshot (from N2)
- [G2 in progress] controls_test 22 + machines_test 14 failures after L1 floor plan change (stale coordinates?)
## After C1, G1, G2, S1 merges (wave 1 complete, 13 suites green)
- [P1/V3] show desserts and desserts_missed on the results screen (from C1)
- [C2/V3] hide appliances a format's cookbook never needs from Equipment (from C1)
- [B1] recipe weights for the new dishes in 40_customers (from C1)
- [V3] toaster and waffle-iron recipe-book icons framed too low; no button hint for paging recipe book (from C1)
- [V2/C2] blender and toaster models small on counter; pie top reads as spokes (from C1)
- [A2 launched] C1 stations not run against real belts/arms
- [V3] a player who picks 2x MSAA with tilt-shift gets 4x; panel doesn't say so (from G1)
- [OWNER] 2x MSAA + tilt-shift blur seen only on software renderer; unknown on real GPU (from G1)
- [L1/V2] kitchen and storeroom share only two wall spots on Main Street: limits hatch lines (from G2) — design point
- [Q2] "teammate barging past moves the chopper 0.069 m" (was 0.000) after layout change; within limit, cause unknown (from G2)
- [W1 launched] wire S1's 26 new sounds
- [OWNER] nobody has listened to any audio; needs a listening pass (from S1)
## Still to launch: V2 world art (after V1), C2 menus II (pizza, bar), U1 upgrade trees (after A2/A3), B1 balance bot, Q1 perf, V3 interface, R1 release, Q2 QA
## After W1 and V1 merges (15 suites green, 2,517 checks)
- [S2?] sounds wished for: hazard warning one-shot, per-hazard event sounds, rain-on-window, toaster hum (W1); stomps, cheer, grumble, chewing, till, balloon squeak (V1)
- [V2 launched] camera closer (min_distance 12-13, player_focus 0.45) (from V1)
- [V3] icon_renderer should use CharacterLooks.staff() (from V1)
- [A2/Q2] nothing triggers the COOK animation; grill could return it (from V1)
- [V3/Q2] faces unreadable at default camera; queue faces away; hands roughly meet items (from V1)
- [Q2] online cosmetics unit-tested only (from V1)
## After A2 and A3 merges (17 suites green, 2,809 checks; net_serving passes)
- [Q2] flaked once under load: test_runner "holding GRAB lifts a counter that has a tomato on it" (2 checks), places_test "the stack of four rattled out of their hands" — did not repeat; harden timing
- [X1 launched] end-to-end crate-to-table proof in 3 places + online; tube/chute hide on clients; assembler plate/jam gaps
- [U1 launched] upgrade star gates compare current rating (A3 report); pacing of all plans
- [V1 note] worker.gd set_state now calls setup() only when staff type changes (A3)
- [B1] serving_test takes 4-5 minutes; pass "keeps warm" is look only (hot food doesn't cool) — design note
- [A?] no pre-rinse part: machine-loaded sink still needs hands (A3)
## After C2 and U1 merges
- [Q0 launched] test_runner flakes under load (C2 saw 4/16); harden
- [A2-followup -> X1/Q2] glass dispenser + arm for strained drinks; freezer loose-scoop release for fried ice cream; layered dishes need assembler (C2)
- [V3/Q2] Equipment filter hides Mixing Bowl in Diner/Parlor (brownie lists it in needs); filter is UI-only (C2)
- [V3] pizza slices use the "Dessert Stand" fixture name; rename to a neutral "Serving Stand" (C2)
- [N/Q2] pasta lift / work animations show on host only; clients see state (C2)
- [V3] Equipment tab row gate should use w.build.stars_best() (U1)
- [B1] U1 least-sure numbers: 50% of takings to upgrades; takings curve; rating climb 3 stars by day 14; payback of $1000+ levels; place plans at 2.5-3 stars; rent-day evenings for a struggling crew
- [U-later] not done: waiter carrying two dishes, busser range, carry two small items, second delivery, bulk crates (U1)
- [COORD] never pkill by broad pattern: other worktrees run the same test scenes

## From T1 (Teaching)
- Catalog should show "Free" for prices in the Test Kitchen (V3)
- Coffee shop's oven is named "Pizza Oven": rename per restaurant type or to a neutral "Deck Oven" (Q2)
- Time controls in the Test Kitchen act on the host only (Q2: confirm clients see it / document)
- Layout codes do not carry knocked-through doorways or hatches (Q2)
- [Q2] menu_test dessert block (6 checks) failed once under load with 4 agents running; passed alone. Harden waits.

## From V2 (World art), merged
- [V3] with the closer camera the "Today" panel + toasts cover a quarter of the screen during prep: collapse after a few seconds / shrink
- [Q2/V3] weak spots named by V2: fire still small; heat shimmer barely visible; empty lot grass on Main Street; hatches never seen in a screenshot; interiors at noon look clean
- [Q1] primitives up ~25-35% (383k -> 485k on Low): check Low preset cost, cull surroundings on Low
- [COORD] rendered screenshots time out (240 s) when load > 10: use TMO=900 or wait

## From X1 (automation proof), merged
- [A4 to launch] nothing restocks hoppers from the dock: extend the Stocker to refill hoppers (closes the loop: fully self-running day)
- [A4] station bar line has no way to add dip; glass dispenser+arm for strained drinks; freezer loose scoop (from C2)
- [B1] throughput: base burger line 12.8/min, single grill is the bottleneck; keeps ~5 full tables fed
- [V3/Q2] lamps: 9 green / 19 amber on a healthy line: amber "waiting" may read as a problem; consider a calmer idle colour
- merge note: order_valve allows want+slack (U1) but never more than the end assembler's cap (X1)

## From Q0 (test hardening), merged
- All flakes were test bugs (timer vs physics steps; unseeded order dice; freed pile). Rule now in SPEC section 2; helpers TU.until / TU.sim
- [Q1 launched] customers and cookers tick in _process, day clock/hazards/player in _physics_process: drift on slow machines -> one clock
- [Q2] one test_runner run died silently at 57 s with no summary (rerun passed): unknown cause; watch for it
- Running now: B1 balance, V3 interface, A4 close the loop, Q1 performance. Then R1 release (alone), Q2 final QA.

## From V3 (Interface), merged
- [Q2] two near-identical toasts in prep: "Opening stock — on the house!" and "Opening stock: on the house!" (dedupe)
- [Q2] V3 weak spots: long recipe-book pages shrink to ~12 px; focus pointer can sit on neighbouring tab; name-tag outline; people box only shot offline; fixture icons show cabinet base; new-game panel empty space; logo "decent but not great"
- [R1] loading screen from Q1 to be restyled with ui_theme tokens (docs/dev/INTERFACE.md)
