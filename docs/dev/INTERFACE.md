# The interface: how Mise en Chaos looks and reads

Everything on screen is drawn in code. This page is the rulebook for any
screen, panel or HUD element added later, so it matches what is there. The
source of truth is `scripts/ui/ui_theme.gd` (tokens and helpers); the test
`tests/interface_test` holds screens to these rules.

## Identity

- **Name and mark.** The wordmark is `GameLogo` (`scripts/ui/game_logo.gd`):
  "MISE EN" in paper letters on a teal ticket ribbon (perforated edges, folded
  tails), "CHAOS" in big cream slab letters knocked about (each tipped and
  nudged), with a tomato-red extruded edge and an ink outline, plus a flying
  tomato slice, a curl of steam and a few crumbs. It scales to any size
  (designed at 600 × 300) and tumbles in on the title screen (instantly with
  reduced flashing).
- **App icon.** `icon.svg`: a chef's hat knocked askew on a teal tile, a tomato
  slice flying off. Hand-written SVG paths; no fonts, no outside art.
- **Fonts.** Alfa Slab One (display) and Rubik (Regular, Medium, Bold), both
  SIL Open Font License, licence files in `art/fonts/`. No other fonts.
- **Look in one line.** Warm paper cards with thick ink outlines and a hard
  drop shadow, like order slips pinned up in a busy kitchen.

## Palette

Use the `UITheme` constants; never a new colour without adding it here.

| Token | Hex | Use |
|---|---|---|
| `PAPER` | `f6eedf` | panel background |
| `CARD` | `fffaf0` | cards inside panels, toasts, tickets, button faces |
| `PAPER_DEEP` | `e8dcc6` | pressed buttons, tracks, quiet borders |
| `INK` | `2e2622` | outlines and text |
| `INK_SOFT` | `6b5d52` | secondary text (6:1 on `CARD`) |
| `ACCENT` | `2f7f7a` | teal: headings, primary buttons, focus outline |
| `ACCENT_TINT` | `e3f1ec` | tips and hint cards |
| `GOLD` | `f2b630` | stars, the focus ring, NEW tags |
| `GOOD` | `3e9c5a` | money in, things done |
| `WARN` | `e39b2c` | coming soon, careful |
| `BAD` | `d24a3c` | money out, stopped, urgent |
| `BAD_TINT`, `WARN_TINT`, `GOOD_TINT`, `LOCKED_TINT` | | card fills for those states |
| `SHADE` | ink at 62% | behind a modal panel (`UITheme.shade()`) |

**Never colour alone.** Every state shown by colour also has a word, a shape
or a pattern (see "Readability" below).

## Type scale

Sizes are interface pixels at 100%; the root's `content_scale_factor` adds
the Interface size and Text size settings on top (up to 1.6×).

| Token | Size | Face | Use |
|---|---|---|---|
| `TITLE` | 44 | display | a screen's title ("Paused") |
| `H1` | 32 | display | a panel's title |
| `H2` | 24 | display | a section |
| `H3` | 20 | display or bold | a column, a card's name |
| `BODY_L` | 20 | bold | buttons |
| `BODY` | 18 | medium | text |
| `SMALL` | 16 | regular | descriptions |
| `CAPTION` | 15 | bold | hints, tags: **the smallest text anywhere** |

`UITheme.label()` raises anything smaller to `CAPTION`, so text still reads on
a 7-inch 1280 × 800 screen. The test fails a visible label below it.

## Spacing and shape

- Spacing comes in steps of 4: `GAP_XS` 4, `GAP_S` 8, `GAP_M` 12, `GAP_L` 18,
  `GAP_XL` 28. Screen edges keep 18 px (`HUD.SIDE`).
- Corners: 14 px for panels (`RADIUS`), 10–12 for cards and buttons, 7 for
  tags. Outlines: 3 px (`OUTLINE`), 2 px for quiet inner cards, 4 px for focus.
- Shadows: hard, straight down, 4–5 px, ink at 28%. No blur.

## Components

- **Panel**: `UITheme.panel()` (paper, ink outline, shadow). Inner cards use
  `UITheme.card(CARD, PAPER_DEEP, 12, 2, false)`. One panel style everywhere.
- **Button**: `UITheme.button(text, callback, size)`. One style, five states
  that differ in more than colour:
  - normal: cream face, ink outline, 4 px shadow;
  - hover: lighter face;
  - focus: warm `FOCUS_BG` face, 4 px teal outline, plus the focus ring;
  - pressed: the face drops by the shadow's height, no shadow;
  - disabled: flat, faded, thin outline.
  Variants keep the shape: `UITheme.primary(b)` (teal face, paper text) for
  the one main action of a screen; `UITheme.danger(b)` (tomato rim) for
  delete, quit, let go.
- **Tag**: `UITheme.tag("NEW")`, `tag("DEAL", WARN)`, a word in a pill.
- **Glyph**: `UIArt.Glyph.make(kind, size)`: warn (amber triangle, !), bad
  (red circle, !), tip / info (circle, i), ok (tick), no (cross), box / tick
  (goal boxes), lock, new (gold burst). Use one beside any state.
- **Button hints**: `UINav.hint_bar([["accept", "Select"], ["back", "Back"]])`
  draws the keys or pad buttons of the device in use (it rebuilds when the
  player switches between keyboard and pad). Game actions use
  `Inputs.glyph_control(device, action)`. Never write a key name in text.
- **Text over the 3D scene** always has an ink outline
  (`UITheme.over_scene(label)`) or sits on a card.

## Focus and devices

- Every screen works with a gamepad alone and a keyboard alone. When a panel
  opens it gives focus to its first useful control; when it closes, focus
  goes back to the button that opened it (Settings, Profile) or to the
  screen's main button.
- `UINav` (one on the HUD, one on the title screen) draws a gold focus ring
  and a pointer around whatever has focus (hidden while the mouse is in use,
  steady with reduced flashing), remembers the device used last
  (`UINav.device`) and, if a navigation press finds nothing focused, focuses
  the topmost open panel (`UINav.track(panel)`).
- Back (`ui_cancel`: Esc, pad B / Circle) closes the top panel. Pause opens
  and closes the pause menu. LB / RB (Page Up / Down) switch tabs in the
  settings and the catalog. One press skips the results story.

## The HUD

- Left column: the clock card (day, time, phase, place line, the day bar with
  rush hours hatched), then the hazard card (amber with a draining bar while
  it is coming, red while it bites), then alerts (red cards with a "!").
- Top middle: order slips. Each has the table's colour and name, the dish
  pictures, and a patience bar read three ways: its length, a face (smile,
  flat, cross) and a pattern (plain, striped, densely hatched). Colour-blind
  help adds quarter notches.
- Right column (300 px): money and stars, the Today panel, then toasts
  (newest last, at most four, each with its glyph). Nothing goes in the
  middle of the screen except the short big banners.
- The Today panel opens with the morning (and the evening), then folds to a
  strip (groups and rushes, goals as tick boxes, the rent in one line) after
  8 s or as soon as a local player moves. The overview button or a click opens
  it again.
- Bottom: one card per local player; they narrow (and their prompts wrap)
  when there are many, so six fit at 1920 × 1080.
- Money and stars changes show the amount (+$25, −0.10★); the pulse is
  skipped with reduced flashing.

## The results screen

The day is told in beats: the stars fill half a star at a time, the takings
count up, the day's goals tick (or cross), the best moment of the day gets a
line, milestones and medals land, then the buttons appear with the main one
focused. One press skips to the end; meanwhile the only button is Skip, so
focus is never empty. Joining players see "Waiting for the host…" where only
the host can choose.

## Readability (colour-blind and small screens)

- Patience: bar length + face + pattern. Doneness rings: a tick beside the
  ring in the perfect zone, a warning triangle once past it; colour-blind help
  adds ink ticks between stages. Machine lamps: a "!" sign over a stopped
  machine (and with colour-blind help, play and pause signs too;
  `LampSign`). Team colours always come with the player's or table's name.
  Affordability: "$40 short" under the price. Locked things: a padlock and
  the reason in words.
- `Settings.reduce_flashing()`: no pulses, shakes, blinking or bouncing; the
  same information stays on screen.

## Checking your work

- `tools/dev/gd.sh test interface_test`: layout at 1280 × 720, 1280 × 800 and
  1920 × 1080, focus, Back, the Today strip, the results story, client-only
  states, Test Kitchen prices, the equipment rule.
- Screenshots: `tools/dev/gd.sh shot out.png --win=1280x800 ...`
  (`--win` now sizes the window), `--scenario=prep|prep_folded|pause`,
  `--results-end` (the results with the story told).
