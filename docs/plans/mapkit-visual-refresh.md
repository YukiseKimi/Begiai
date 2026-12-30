# MapKit visual refresh

Status: done

## Goal

Give Bėgiai's map the crisp, architectural feel of `tokyo.martiano.me` while staying 100% native to SwiftUI and MapKit with zero third-party dependencies: framed dark-bordered rail ribbons, selection dimming that isolates the chosen line or station's lines, a one-tap 3D/2D tilted perspective with Apple Maps' realistic 3D buildings, and a compact right-edge Liquid Glass control stack.

## Approach

### Key design decisions

1. **One dark casing polyline per track corridor (not per line stripe).**
   - In `BegiaiKit`, add `TrackStripes.casingWidth(lineCount:highContrast:)` alongside `TrackStripes.width`.
   - Single-line tracks draw a `3.0 pt` colored stroke inside a wider dark casing (`5.0 pt`, or `6.0 pt` with High Contrast / Differentiate Without Color).
   - Shared corridors (`count > 1`) draw one centered casing polyline along `track.coordinates` spanning the whole multi-line band (`count * 2.0 + 0.4 + 2 * border`) underneath the offset stripes. This gives the unified bordered-ribbon look at minimal polyline count (one extra `MapPolyline` per `Track`, not per line).
   - Casing tint adapts to Light and Dark appearance (charcoal ink in Light mode so vivid lines separate cleanly from pale terrain; deep black-navy in Dark mode so lines do not bleed into roads or buildings).

2. **Zero-recompute selection dimming on tracks and trains.**
   - In `BegiaiKit`, add a pure `MapFocus` helper (`activeLines(forTrainTrip:in:)` and `activeLines(forStation:in:)`) that resolves which line indices belong to the current `PageSelection?`:
     - `.train(id)` highlights that train's line.
     - `.station(index)` highlights every line whose trips stop at that station.
     - `nil` highlights all lines (no dimming).
   - `canvas.stripes` keeps its existing cache boundary (only recomputed on `metresPerPoint`, `differentiateWithoutColor`, or `store.revision`). At render time, `TrainsMap` draws dimmed casings and stripes first (low opacity) and active casings and stripes on top at full opacity — zero geometry math on selection changes.
   - Non-focused train markers receive `dimmed: Bool` on `TrainLook` (which stays `Equatable`) and soften to reduced opacity while remaining fully tappable and VoiceOver-accessible.

3. **Opt-in 3D tilted perspective with realistic 3D buildings (`3D`/`2D` toggle).**
   - Add a pure `MapPerspective` helper in `BegiaiKit` defining the tilted pitch (`50°`), flat pitch (`0°`), and the threshold (`> 5°`) at which a manual two-finger tilt counts as 3D mode.
   - Track `cameraCenter` and `cameraPitch` on `MapCanvasState` inside `.onMapCameraChange`.
   - Switch `.mapStyle` in `TrainsMap` to `.standard(elevation: is3D ? .realistic : .flat, emphasis: .muted, pointsOfInterest: .excludingAll)` so Apple Maps' native 3D buildings appear in Vilnius, Kaunas, and Klaipėda whenever 3D is active, while 2D mode stays flat and lightweight.
   - Update `FollowedCameraTracker` to pass `pitch: canvas.cameraPitch` into `MapCamera(...)` so following a train preserves 3D tilt instead of snapping flat on every frame.
   - Cold launch stays flat (`2D`) at `.region(.lithuania)` so the Lithuania-wide overview stays undistorted and existing UI journeys remain deterministic; one tap on `3D` tilts the current camera in place (without animation when Reduce Motion is enabled).

4. **Close-up generic 2D multi-car train silhouette (honest to timetable data).**
   - Add `TrainsPacing.isCloseUpZoom(distance:)` (`distance < 12_000 m`) in `BegiaiKit` so zoomed-in city/follow views switch from the compact bullet capsule to a crisp, generic 3-car top-down 2D train silhouette (pointed cab nose, articulated gangway joints, roof detail, subtle headlights/windscreen, line-colored body) without claiming a specific LTG Link rolling-stock model.
   - Keep the exact same center-aligned tap area, station-ring center overlay when standing, `chosen` scale, `dimmed` opacity, High Contrast / Differentiate Without Color outline, and VoiceOver label/actions as `TrainCapsule`.

5. **Compact right-edge Liquid Glass control stack.**
   - Extract the trailing map overlay in `TrainsMap.swift` into `Begiai/Features/Map/MapControlsStack.swift`, grouping camera controls (`3D`/`2D` toggle, Fit Lithuania overview reset, and `LocateButton`) inside a vertical Liquid Glass pill (`GlassEffectContainer`) with `AboutButton` and `MapCompass(scope: mapScope)` below it.
   - Every button keeps a minimum `44×44 pt` hit area capped at `.xxxLarge` with `accessibilityShowsLargeContentViewer`, leaf-only `.accessibilityIdentifier`s (never on containers), and preserves existing `A11yID.Map.locate` and `A11yID.About.open` identifiers.
   - Preserve `.padding(.trailing, max(0, insets.trailing - canvas.safeTrailing))` so the stack sits cleanly beside `MapColumn` on the open iPhone Duo and above the half-height `LinePanel` on compact iPhones.

### Main alternative rejected

- **Replacing MapKit with MapLibre Native + custom Metal 3D trains + self-hosted Protomaps/OSM tiles.**
  Rejected because it adds a large third-party SDK, requires tile hosting or heavy bundle assets, has sparser Lithuanian OSM building-height data than Tokyo's PLATEAU dataset, and gives up native SwiftUI `Map` simplicity and zero-cost Apple Maps hosting. The native MapKit refresh delivers ~70–80% of the visual impact with zero dependencies.
- **Starting in 3D tilted mode by default at country zoom.**
  Rejected because a 400 km tilted country view foreshortens northern Lithuania where no 3D buildings are visible anyway, and risks shifting train marker hit-boxes in cold-launch journeys. Opt-in 3D via a 1-tap control shines when zoomed into cities or following a train.

## Steps

1. **Add pure geometry, focus, perspective, and close-up zoom rules to `BegiaiKit` with unit tests.**
   - Extend `BegiaiKit/Sources/BegiaiKit/Motion/TrackStripes.swift` with `TrackStripes.casingWidth(lineCount:highContrast:)`.
   - Extend `BegiaiKit/Sources/BegiaiKit/Motion/TrainsPacing.swift` with `TrainsPacing.closeUpZoomDistance` (`12_000 m`) and `TrainsPacing.isCloseUpZoom(distance:)`.
   - Add `BegiaiKit/Sources/BegiaiKit/Motion/MapVisualRules.swift` containing `MapFocus` (active lines for a trip or station) and `MapPerspective` (target pitch, `is3D(pitch:)` threshold, toggled pitch, distance cap on entering 3D).
   - Add headless unit tests in `BegiaiKit/Tests/TimetableTests/Motion/MapVisualRulesTests.swift` covering single-line & multi-line casing widths (standard + high contrast), train selection focus, station interchange focus, unknown/empty IDs, close-up zoom threshold, and 2D/3D pitch toggling.
   - Done when: `script/test.sh unit --area timetable` passes.

2. **Render dark track casings and selection dimming on the map.**
   - Update `Begiai/Features/Map/TrainsMap.swift` so `canvas` stores corridor casings alongside stripes (rebuilt only when `buildStripes()` runs), computes `activeLines` from `selection` + `store.timetable`, and renders dimmed casings/stripes beneath highlighted casings/stripes.
   - Add `dimmed: Bool` to `TrainLook` and `TrainCapsule` (`Begiai/Shared/TrainCapsule.swift`) so non-focused lines' trains soften cleanly when another line or station is selected while keeping full tap and VoiceOver support.
   - Respect `colorScheme`, `markerStyle.highContrast`, and `accessibilityDifferentiateWithoutColor` for casing opacity and width.
   - Done when: `script/test.sh check` passes.

3. **Add close-up generic 2D multi-car train view.**
   - Track `closeUpZoom` on `TrainsModel` (`Begiai/Features/Map/TrainsModel.swift`) from `TrainsPacing.isCloseUpZoom(distance:)`.
   - Add a `closeUp: Bool` look mode to `TrainCapsule` / `TrainSymbol` (`Begiai/Shared/TrainCapsule.swift`) rendering a crisp generic 3-car top-down silhouette with articulated joints, cab windscreens, and line-colored body while preserving the station ring overlay, tap target math, label gap sizing, and High Contrast outlines.
   - Wire `closeUp` through `TrainsLayer` and `TrainLabel.gaps` so destination labels stay clear of the longer close-up silhouette.
   - Done when: `script/test.sh check` passes.

4. **Add 3D/2D tilted perspective and realistic elevation support.**
   - Track `cameraCenter` and `cameraPitch` on `MapCanvasState` in `Begiai/Features/Map/TrainsMap.swift`.
   - Switch `.mapStyle` to use `elevation: is3D ? .realistic : .flat` (where `is3D` reflects `MapPerspective.is3D(pitch: canvas.cameraPitch)` or an explicit toggle target).
   - Update `FollowedCameraTracker` to preserve `canvas.cameraPitch` when updating `MapCamera` during follow mode.
   - Add camera actions for toggling 3D/2D pitch in place and resetting to `.region(.lithuania)` (`pitch: 0`), honoring `accessibilityReduceMotion`.
   - Done when: `script/test.sh check` passes.

5. **Build the refreshed right-edge Liquid Glass control stack, accessibility IDs, and strings.**
   - Add `Begiai/Features/Map/MapControlsStack.swift` with a grouped vertical Liquid Glass pill (`3D`/`2D` perspective button, Fit Lithuania reset button, `LocateButton`), followed by `AboutButton` and `MapCompass`.
   - Wire `MapControlsStack` into `TrainsMap.swift` in place of the existing `VStack`, keeping the trailing Duo column inset and compact-iPhone clearance.
   - Register `A11yID.Map.perspective` and `A11yID.Map.fitNetwork` in `Begiai/A11yID.swift` and regenerate `A11yID.md` via `script/test.sh a11y`.
   - Add English strings with comments to `Begiai/Localizable.xcstrings` for the new controls (leaving `lt` entries for human review per `docs/plans/ux-improvements.md`).
   - Done when: `script/test.sh check` passes.

6. **Add UI journey checks and verify visually on iPhone and iPhone Duo.**
   - Add screen-helper methods for the `3D`/`2D` toggle and Fit Lithuania button in `BegiaiUITests/Support/Screens/MapScreen.swift`.
   - Extend `BegiaiUITests/LocateJourney.swift` and `BegiaiUITests/DuoJourney.swift` to verify the new map controls exist, are hittable beside `MapColumn`, and toggle 3D/2D accessibility label/value cleanly without breaking train selection or Locate.
   - Run the touched UI journeys on iPhone 17 Pro and open iPhone Duo (where simulator is available) and inspect light/dark + 3D/2D + selected-line screenshots.
   - Done when: `script/test.sh check` passes and `script/test.sh journey LocateJourney TrainJourney DuoJourney` passes (or, if simulator is unavailable in this environment, document the exact command to run on-device/Xcode).

## Tests

- **Headless unit tests (`TimetableTests`):** `MapVisualRulesTests` verifies casing width math (single, shared, high-contrast), `MapFocus` active-line resolution for trains and multi-line stations, and `MapPerspective` pitch toggling & manual-tilt detection.
- **Static & build checks (`script/test.sh check`):** `swift-format lint --strict`, `A11yID.md` drift check, all headless `BegiaiKit` unit tests, and Release build check.
- **UI journeys (`BegiaiUITests`):** `LocateJourney`, `TrainJourney`, `StationJourney`, `AboutJourney`, `DuoJourney`, and `AccessibilityAndErrorJourney` confirm no regressions to existing map buttons, train hit-testing, Duo column clearance, or VoiceOver/accessibility identifiers, plus coverage for the new `3D`/`2D` and Fit Lithuania buttons.
- **Visual verification:** Check Light & Dark mode, city-zoom 3D buildings in Vilnius/Kaunas, track casings on the Vilnius–Lentvaris–Kaunas shared corridor, selection dimming on a picked train/station, and compact vs. open Duo control-stack clearance.

## Risks & unknowns

- **MapKit polyline count & frame rate:** Adding one casing `MapPolyline` per `Track` adds ~20–40 static polylines inside `TrainsMap` (outside `TrainsLayer`, so 30 FPS train motion does not re-diff them). Still worth verifying pan/zoom smoothness and ensuring casing + stripe ordering stays deterministic when splitting into dimmed and highlighted groups.
- **MapKit `MapCamera` pitch clamping at high altitude:** At country distance (~400 km), MapKit clamps the effective pitch lower than `50°`. If a user taps `3D` while zoomed all the way out, `cameraPitch` reported by `.onMapCameraChange` may be smaller than `50°` (or stay near `0°`). We should test how MapKit clamps pitch at Lithuania distance — if it clamps below `5°`, tapping `3D` at country distance should either zoom in slightly (e.g. cap distance to ~90–120 km) or keep an explicit `prefers3D` flag synced with pitch changes so the toggle never feels broken.
- **SwiftUI `Map` camera reset on `FollowedCameraTracker`:** When following a train in 3D, `FollowedCameraTracker` sets `position = .camera(...)` on each coordinate tick. Passing `pitch: canvas.cameraPitch` preserves user tilt, but we must make sure toggling 3D/2D while following updates `canvas.cameraPitch` immediately so the next coordinate tick does not revert the toggle.
- **Compact screen vertical budget:** With `LinePanel` at `.half`, visible map height above the panel is ~320–340 pt on standard iPhone. Grouping `3D`, Fit Lithuania, and Locate tightly in one vertical glass pill (~132 pt) plus About (~44 pt) keeps total height under ~200 pt so the stack never collides with the panel or tab bar.
- **Simulator availability in this environment:** Earlier in this session `CoreSimulatorService` was unavailable inside this environment; `script/test.sh check` (format, a11y, headless unit, Release build) will run here, while simulator UI journeys and simulator screenshots may need Xcode/device execution if CoreSimulator remains unavailable.

## Progress

- [x] 1. Add pure geometry, focus, perspective, and close-up zoom rules to `BegiaiKit` with unit tests
- [x] 2. Render dark track casings and selection dimming on the map
- [x] 3. Add close-up generic 2D multi-car train view *(reverted after simulator review; keeping `TrainCapsule` across all zoom levels)*
- [x] 4. Add 3D/2D tilted perspective and realistic elevation support
- [x] 5. Build the refreshed right-edge Liquid Glass control stack, accessibility IDs, and strings
- [x] 6. Add UI journey checks and verify visually on iPhone and iPhone Duo
