# Bėgiai

An iPhone app that tracks **LTG Link** trains across Lithuania in real time, estimated from the official GTFS timetable (not live GPS).

> Independent project — not affiliated with LTG or LTG Link. Currently in beta on TestFlight.

<p align="center">
  <img src="docs/map.gif" width="340" alt="Dark-mode map of Lithuania playing at 30× speed with moving LTG Link trains, station hub icons, and the 24-hour timetable scrubber">
</p>

<p align="center">
  <img src="docs/01-map.jpg" width="150" alt="Lithuania rail map in light mode with hub icons, clock pill, and unified search panel">
  <img src="docs/02-line-detail.jpg" width="150" alt="Selected Vilnius – Kaunas line framing the corridor with frequency and active trains">
  <img src="docs/03-board.jpg" width="150" alt="Kaišiadorys LED departure board with line-colour bars and dual-corridor highlight">
  <img src="docs/04-line-diagram.jpg" width="150" alt="End-to-end Line Diagram for Vilnius – Kaunas">
  <img src="docs/05-scrubber.jpg" width="150" alt="Dark-mode map with the expanded 24-hour rush-hour histogram scrubber playing at 30×">
</p>

## Highlights

- **Live timetable map:** Parallel coloured track stripes on shared corridors, native SF Symbol station markers (`tram.fill` for multi-line hubs, `tram.circle.fill` for stops), haloed labels, and collision-free train labels at city zoom.
- **Line focus & unified search:** Tap any line to isolate and frame its corridor with rush/midday frequency, active trains, and stops. Search stations and lines together without Lithuanian diacritics, and star favourites locally.
- **Tappable LED departure boards:** Station boards show colour-coded departure rows with countdowns within the hour; tap any active or upcoming train to open its stop timeline.
- **24-hour scrubber & map HUD:** Floating Vilnius clock pill expands a 24-hour rush-hour histogram with drag scrubbing, `30×` playback, and one-tap live reset, alongside a quick display popover (`Auto / Light / Dark`, larger markers, high contrast) and 2D/3D toggle.
- **Line Diagram, Live Activities & iPhone Duo:** Swipeable end-to-end line diagrams, Lock Screen & Dynamic Island tracking for followed trains, and a side-column layout on unfolded iPhone Duo.
- **Accessible & private:** Full VoiceOver, Dynamic Type, Reduce Motion, English/Lithuanian localization, daily GTFS refreshes, optional tip jar, and zero accounts, ads, or tracking.

## Quick Start

**Requirements:** Xcode 27 · iOS 26+ · Swift 6.2 · Zero third-party dependencies.

Open `Begiai.xcodeproj`, select the `Begiai` scheme, and run on an iPhone simulator or device.

Rebuild `Begiai/timetable.json` from the latest GTFS feed:

```sh
script/bundle.sh               # download GTFS feed and rebuild Begiai/timetable.json
script/bundle.sh --no-download # reuse the cached feed
```

[`.github/workflows/timetable.yml`](.github/workflows/timetable.yml) runs this daily and publishes the timetable, support, and privacy pages to [GitHub Pages](https://yukisekimi.github.io/Begiai/).

## Layout

| Path | Role |
| --- | --- |
| `Begiai/` | SwiftUI app views, navigation, `Localizable.xcstrings`, and `A11yID.swift` |
| `BegiaiKit/` | Headless Swift package: GTFS models, `MotionEngine`, `TimetableHistogram`, `PreviewClock`, and `begiai-bundle` |
| `BegiaiWidgets/` | Live Activity and Dynamic Island views for followed trains |
| `BegiaiUITests/` | Hermetic UI journeys driven through screen helpers in `Support/Screens/` |
| `script/` | `test.sh` (test runner), `bundle.sh` (GTFS builder), and `readme-gif.sh` (demo recorder) |
| `docs/` & `Store/` | README visuals, design notes, and App Store assets |

## Tests

Run all checks through `script/test.sh <lane>`:

| Lane | What it runs |
| --- | --- |
| `check` | `format`, `a11y --check`, `unit`, and unsigned Release `build` (run before committing) |
| `unit [--area <id>]` | Headless `swift test` in `BegiaiKit` (~1 s) |
| `journey [<Journey> ...] [--no-build]` | UI journeys on `$BEGIAI_SIM` using `--sealed` pinned-clock launches |
| `formal` | TLA+ model checks in `Verification/` (requires Java) |
| `all` | `check` followed by `journey` |

## Data & Privacy

Timetable data comes from Lithuania's open GTFS feed at [visimarsrutai.lt](https://www.visimarsrutai.lt/gtfs/). Positions are timetable interpolations and do not reflect live delays or cancellations.

Privacy policy: [yukisekimi.github.io/Begiai/privacy.html](https://yukisekimi.github.io/Begiai/privacy.html)
