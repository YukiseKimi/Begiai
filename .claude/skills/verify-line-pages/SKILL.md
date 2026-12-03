---
name: verify-line-pages
description: Model-check the Line Diagram's line pages with TLA+ (script/test.sh formal). Use when you change LineDiagramPage, update(at:), the chips, the horizontal page scroll, onScrollPhaseChange, onChange(of: chosen.id), or how a new timetable reaches the Line Diagram, and when the formal lane says the covered code changed.
---

# Verify the Line Diagram's pages

The Line Diagram (`Begiai/Features/LineDiagram/LineDiagramTab.swift`, `LineDiagramPage`) shows a page for
each line side by side. Several things change which line shows, in any order: a chip tap, a sideways swipe,
VoiceOver's swipe up or down on the line's name, the once-a-second refresh, and a new timetable. A TLA+
model of that code tries every order of those events, with up to 3 lines and 2 timetables, and checks
three rules:

| Rule (invariant) | In plain words | The harm if it breaks |
| --- | --- | --- |
| `TrainsFit` | No spine draws a train past its line's last station, and no page asks for a line the timetable does not have. | The app crashes with an index out of range in `LineSpine`, as it did on 2026-11-27 when the line changed. |
| `AtRest` | Once nothing moves, the page in view and the chips' highlight show the chosen line. | The rider sees one line and the app thinks another is chosen; the next launch opens on the wrong line. |
| `ChosenHasTrains` | Once nothing moves, the chosen line's trains are worked out. | The chosen line shows no trains. |

## Run it

```bash
script/test.sh formal
```

It takes a few seconds and needs Java (`brew install openjdk`). It downloads the pinned `tla2tools.jar`
(1.7.4, checked by SHA-256) into `~/Library/Caches/Begiai/tla` the first time. It prints one of:

- `GREEN formal`: the real code passes, and each broken variant still fails, so the check can still catch a break.
- `RED formal` with `✗ LinePages/real`: a rule breaks. It lists the steps of the shortest bad order.
- `RED formal` with `✗ LinePages/<variant>`: a broken variant passed, so the model no longer guards that code. Fix the model.
- `RED formal` with "code they describe changed": the models pass, but `LineDiagramTab.swift` changed since the model was last checked against it. See "Keep it in step" below.

Read every result, failing or passing, with the pstack `/statechart` skill on `Verification/LinePages/LinePages.tla`.
A failure becomes its shortest path in plain words; a pass becomes a chart of how the pages move between states.

## What the model is, and where each part is in the code

The files are in `Verification/LinePages/`: `LinePages.tla` (the model), `real.cfg` (the code as it is), one
`.cfg` per broken variant, and `COVERAGE` (the covered file and its git blob at the last check).

| Model | Code in `LineDiagramPage` |
| --- | --- |
| `Current`, `Lines`, `Drawn`, `Trains(i)` | `let current = workedOut == store.revision`, `let lines = current ? lines : []`, and `trains: current ? placed[line.id] ?? [] : []` |
| `Chosen`, `Shown` | `let chosen = lines.first { $0.name == chosenName } ?? lines.first`, and `if let chosen, let engine = store.engine` |
| `Update` | `update(at:)`: the lines, and `placed` for the chosen line and the lines beside it, then `workedOut = store.revision` |
| `OnChosen` | `.onChange(of: chosen.id, initial: true)`: slide `page` to the chosen line, without animation on first show, with Reduce Motion or with VoiceOver (`reduceMotion` in the model) |
| `Rest`, `ChooseResting` | `.onScrollPhaseChange`: at `.idle`, the line of `page` becomes `chosenName` |
| `ChipTap`, `Adjust` (`Choose`) | `LineChip`'s button and `LineFacts`' `accessibilityAdjustableAction`, which write `chosenName` |
| `DragStart`, `DragTo`, `DragEnd`, `AnimStep` | the horizontal `ScrollView` with `.scrollTargetBehavior(.viewAligned(limitBehavior: .always))` and `.scrollPosition(id: $page)` |
| `Tick`, `NewTimetable` | the `TimelineView` second and `store.revision`, through `.onChange(of: DiagramMoment(...))` |
| `GuardByRevision`, `SlideToChosen`, `ChooseOnIdle` | settings for the three guards above; `real.cfg` sets each `TRUE`, each other `.cfg` sets one `FALSE` |

What the model assumes, each a fact about SwiftUI that the model does not check:

- SwiftUI runs every `onChange` handler a change sets off before it takes the next touch, tick or timetable (`Busy`).
- `.scrollPosition(id:)` reports the page the pages come to rest on; on the way it may or may not report each page.
- A swipe moves at most one page from where it started (`.viewAligned(limitBehavior: .always)`).
- A train's row is taken as its line's last station, the worst case for `TrainsFit`.

What it leaves out: drawing, layout, the chip row's own scrolling and highlight frames (`LineChips`),
VoiceOver focus (`@AccessibilityFocusState`, `focusOnChosen`), the sheet and the column, stars, and more than 3 lines or 2
timetables. A pass covers the model within those bounds, not the app. The journeys
(`script/test.sh journey LineDiagramJourney`) still check the real screens.

## When it fails on the real code

1. Turn the steps into the code's words with `/statechart`, and find each step in the table above.
2. Decide whether the app can really take those steps in that order. If it can, it is a bug in the app:
   report it with the steps, and do not weaken a rule or the model to make it pass. Change product code
   only when the user asks.
3. If the app cannot take those steps, the model is wrong about the code (a modeling error). Fix the
   action that allowed it, say why in a comment that points at the code, and run it again.

## Keep it in step with the code

`COVERAGE` records the git blob of `LineDiagramTab.swift` when the model was last confirmed against it.
The formal lane prints RED when the file's blob differs. Then:

1. Read the diff of `LineDiagramTab.swift` since that blob (`git log -p -- Begiai/Features/LineDiagram/LineDiagramTab.swift`).
2. If the change touches a row of the table above, change the model's matching action, so the model
   still does what the code does. If it removes or adds a guard, change or add a setting and a broken
   variant `.cfg` whose first line names the rule it must fail on.
3. Run `script/test.sh formal` until the real code passes and each variant fails, or until you have a
   real counterexample to report.
4. Only then write the file's new blob into `COVERAGE` (`git hash-object Begiai/Features/LineDiagram/LineDiagramTab.swift`).
   Never move the blob forward without reading the change against the model.

To change the bounds, edit `NamesOf`, `StationsOf` and `MaxRev` in `LinePages.tla`. Keep a later
timetable where a line id has fewer stations than before, or `TrainsFit` stops testing anything.
