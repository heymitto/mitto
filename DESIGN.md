---
project: mitto
status: locked
updated: 2026-12-19
owner: 01_director
---

# DESIGN: Mitto (Mac menu bar app + iPhone app)

One identity for both apps. Code takes colours from `app/Shared/Theme.swift` only (compiled into the Mac app,
its widget and the iPhone app). No raw colour, font size or gap outside this file and the system's own styles.

## 1. Visual thesis
- **Idea:** a quiet guardian that only speaks when you slip; the apps stay out of the way and look like the system.
- **Visual source:** the app icon, a sly creature peeking up from the bottom edge (made in Google Flow); the menu bar mark, gold-and-violet wings (`app/Sources/Mark.swift`).
- **Reference standard vs banned motif:** Apple's own Settings and Screen Time | standard: native rows, one accent,
  values on the right | banned motif: copying Screen Time's charts or colours.

## 2. Slop pre-flight
- **Default a builder reaches for:** a purple gradient hero, glassy cards, a custom tab bar, explaining captions.
- **Banned (1st + 2nd wave):** gradients and glows (one exception kept: the habit card's one-violet fade, Home.swift `hero`); grey subtext under titles (L-81, Or 2026-12-19); a second accent
  (system blue on the Mac, orange as decoration); hand-drawn copies of system controls, except the shared ones in §8 (Or 12-19: "custom violet-tinted segmented pickers", "matched violet primary CTAs").
- **Spent / rejected:** three "first screen" directions Or called garbage (12-18); the "Watching" control he called awful;
  subtext under titles (12-19).

## 3. Colour (Theme.swift)
| Token | Light | Dark | Role |
|---|---|---|---|
| `angel` (accent) | `#5C47C7` | `#A899F2` | Every switch, chosen state, primary button, active step. Both apps. The values are violet's; the user picks the accent (below). |
| `square` | `#5C47C7` | `#5C47C7` | Icon squares behind a white symbol: the iPhone's habit rows and the Mac's Settings sidebar (Or 12-20: "i liked the icons in settings in color"). |
| `ramp(habit)` | 4 violet steps | reversed | Today's bar only. |
| warning | system `.orange` | system `.orange` | Problems only (not running, no camera). Never decoration. |
| ok | system `.green` | system `.green` | Connected / watching dot. |
| grounds, ink | system | system | `windowBackgroundColor`, `.primary`, `.secondary`. Never pure hex. |
**Appearance (Or 12-20).** `Accent`: violet (default, the icon's) plus blue, teal, green, orange, pink, each a `base` (square and light-mode accent, at least 4.5:1 under white text) and a `dark` (accent on black). `ramp` is mixed from them. Theme: System, Light or Dark. Both live in settings.json (`accent`, `theme`), so the Mac and the iPhone change together. The app icon and the menu bar wings keep their own colours.

The notch cue is orange by default (`cueColor`, Cue.swift, Settings › Cue › Color): it is the warning itself, seen on the screen edge.

## 4. Type
- System font only (SF Pro / SF Pro Rounded where already used). iPhone uses text styles (`.body`, `.headline`, …) so
  Dynamic Type works; the Mac uses the sizes already in `SettingsView.Look`.
- Counts use `.monospacedDigit()`.
- One word for the event: **catch / catches** ("7 catches"). "Sound" is what you hear, "cue" what you see.

## 5. Spacing and surfaces
- Scale: 4, 8, 12, 16, 24, 32 pt. iPhone gutter 16 (system inset lists); Mac page padding 20 (existing).
- Depth: ground → grouped section → sheet. Max 3.
- Radii: system (`.insetGrouped`, `.capsule`, `RoundedRectangle(cornerRadius: 12/10)` already in code).
- Icons: SF Symbols only.
- Content under the iPhone's floating tab bar gets a bottom inset as tall as the bar.

## 6. Motion
- System animations only; no animation on toggles beyond the system's. Honour Reduce Motion.

## 7. Registries
- Product UI: native SwiftUI controls (Form, List, Toggle, Picker menus) plus the shared §8 controls. Nothing else hand-drawn that the
  system provides.

## 8. Shared controls (Theme.swift)
Both apps draw these from `app/Shared/Theme.swift`; neither app styles its own.
| Token | Look | Use |
|---|---|---|
| `.angelProminent` button | capsule, `square` fill, white semibold label | The one main action of a screen (Pause, Resume, Set up, Save posture). At most one per screen. |
| `.angel` button | capsule, `angel` at 14% fill, `angel` semibold label | Every other action (Try it, Add app, Pair, Cancel). |
| `Segments` | capsule track at 7% ink; chosen = `square` fill + white text | Two to four short values (0.5 s, 1 s, 2 s), both apps. Mac: beside the title. iPhone: under the title, about 40 pt tall. Longer named lists stay system menus. |
| `Swatches` | one dot per colour, chosen = white tick + ring | The accent (Appearance) and the notch cue's colour (Cue, `Accent.cue`; orange by default), both apps. Mac 16 pt dots, iPhone 28 pt. |
| Mac sidebar | 220 pt; 14 pt symbol in `angel`, no tile; chosen row = `square` fill, white symbol and name, 32 pt tall | Essentials (General, Menu bar, Cue), App (Appearance, Keyboard shortcuts), Help (What’s New, Support, About). The habits are rows on Menu bar; a click opens the habit in place under its row, never a new page (Or 12-20 "a dropdown, not another screen"). |
| Mac page and `Card` | window 780 × 640; page title 22 bold; card 15 pt corners, 16 pt sides, group name inside the card (14 semibold), 18 pt between cards; rows 14 pt medium, 48 pt tall, 15 pt `angel` symbol | Measured on Vorssaint's Settings (docs/research/vorssaint-2026-12-20), Or 12-20. |
| Pictures for choices | theme = a small window per mode (System half and half); menu bar icon = a grid of tiles under the real menu | Or 12-20: a choice you must see is drawn, never a pop-up list of names. |
| iPhone rows | `iconLabel`: SF symbol in `angel` in one 28 pt column, title at `iconIndent` (40 pt); a control under its title (`stacked`) starts at `iconIndent`, never under the symbol. One box per page section, never a box per row | Or 12-20 "inside each section? more icons", "misaligned". |
| Live pictures | Every look you set is drawn above its controls and redrawn on each change: Menu bar = the real menu under the chosen icon (`MenuPreview`), Cue = the screen top with the cue (`CuePicture`, Mac and iPhone), Appearance = `ThemePicture` | Or 12-20 "see how it'll look inside the settings and not guess". |
| Motion | `Segments` fill slides to the new choice (snappy 0.25 s, none with Reduce Motion); the habit card fades its colour with its switch (0.3 s); a page's sections fold in and out (0.25 s) | Or 12-20 "switching animations". |
| `Font.sectionTitle` | title case, semibold, secondary ink | A group's name: Mac 13 pt, iPhone the Form header. Never capitals. |
| `MenuSwitch` / `Toggle.tint(.angel)` | violet on, grey off | Every on/off. |
System pop-up menus stay native on both (a list of named choices). A row's title never wraps: one line, its control beside it.

## 9. Rules every change checks
- L-81: a title gets no grey line under it. Only the reason a control is disabled may show.
- One on/off per habit, in one place per app.
- Selected vs not selected differs in at least two ways (tick + full opacity vs 40%).
