# Bėgiai: make the accessibility audit journey pass

`AccessibilityAndErrorJourney/testAccessibilityAuditAndLargeTextAndHighContrast` audits the map,
a train page and a station board at Accessibility XXXL. It has been red on iOS 27.2 and 27.3:
journeys stop at the first failure, so each audit issue hid the next. The user asked to fix all
of it (2026-12-22, "fix everything"). Fix causes in the app; never skip an audit type. A filter
is kept only for an element the system owns, with evidence, narrowed to that element and type.

## Progress

- [x] Legal link: the map's bottom inset left out the tab bar, so MapKit's Legal link sat under
      the panel. `MapTab` adds the map's bottom safe area. Its 28.6 × 10.7 pt size is MapKit's:
      the audit skips only that element's hit-area issue.
- [x] Train journey: `testATapOnATrainsLabelOpensTheTrain` expected Following after back; the
      app lets the map go on back. The test taps Show train before Follow off.
- [x] 1. Station ring under a standing train (built differently from the plan below: see 1)
- [x] 2. Search field: Dynamic Type cap and its VoiceOver label
- [~] 3. Contrast: prompt, "Scheduled", star and line subtitle fixed; cut-off rows still flagged
- [~] 4. "Potentially inaccessible text": MapKit's label tiles; not filtered yet (needs a call)
- [ ] 5. Train page at AX XXXL: the stop list, then the train audit
- [ ] 6. Board audit
- [ ] 7. Verify: both journeys on 27.2 and 27.3, /journey-repeat, map/station/train/Duo journeys,
      `script/test.sh check`, review SHIP

## 1. Station ring under a standing train

**Now:** at country zoom a station's tap frame shrinks to its 10 pt ring while a train stands
there (`StationMarker.underTrain`), because MapKit gives a touch to the annotation whose frame
holds it: a 44 pt station frame takes the taps around the train. (Tried: a 44 pt frame for both
station and train. MapKit then gave a tap near the train's centre to the station, and
`TrainJourney/testATrainAtAStationLeadsToTheStation` failed.) The audit flags the 10 pt ring.

**Do:** the train over the ring already draws that ring (`TrainCapsule` with `atStation`),
opens the station on a tap on it, and offers the station as a VoiceOver action. So the covered
station marker is a duplicate for VoiceOver: hide it with `.accessibilityHidden(underTrain)` and
keep its 10 pt touch frame. The train's VoiceOver value names the station: "Standing at
Vilnius" (new key, `en` only) in place of "Standing at a station".

VoiceOver users still reach the board: the train's custom action names the station, and the
station's board is also found by search and from the train page's place link.

**Tests:** `MapScreen` finds standing trains by the value's prefix "Standing at ".
`openTrainStandingAtAStation` no longer needs a station element under the train;
`openStationUnderATrain` takes the station name from the train's value.

**Rejected:** a 44 pt accessibility frame with a 10 pt touch frame. MapKit hit-tests the
annotation's frame, and SwiftUI gives no separate accessibility frame.

**Built:** hiding the covered station from VoiceOver was not enough: MapKit then exposes its own
10 pt annotation view as "Map pin". So at country zoom the map leaves out the station's
annotation while a train stands there (`TrainsMap`), and `StationMarker.underTrain` is gone. The
train already draws the ring and opens the station from a tap on it, so taps are unchanged.

## 2. Search field

Removed `.dynamicTypeSize(...accessibility2)` (the audit's "Dynamic Type partially unsupported");
the field grows with the text. Its TextField gets `.accessibilityLabel(Text(.mapSearch))`
("Element has no description": the prompt is empty). Rejected: keeping the cap, which the audit
flags by design. Cost: at Accessibility XXXL the half panel shows only the header; the lines
are below, reached by raising the panel.

## 3. Contrast

Measured from the audit's screenshot (WCAG ratio): `.secondary` on the glass panel takes the
map's tint: "Scheduled" 3.0:1, the `.tertiary` prompt 2.4:1, the empty star 2.9:1. New
`Color.quietText` (`.primary.opacity(0.6)`, `Begiai/Shared/QuietText.swift`): "Scheduled"
5.7:1, prompt 5.1:1. Used for "Scheduled", the prompt, a line's "N trains now" and the empty
star. Rejected: a more opaque panel glass (changes the look of the whole panel).

Open: a row the panel cuts at its bottom edge is flagged, unnamed. Found by bisection (hiding
the count names it: "Vilnius – Kaunas", frame 760–946 in a panel that ends at 791). The audit
measures the cut-off part, which is not drawn. Also fixed on the way: the line list reached
83 pt past the panel under the tab bar (a list touching the safe-area edge grows into it);
`LinePanel` gives the content an 8 pt bottom margin. Lowering the panel to Small does not
help: at this text size the small panel also cuts the search field.

## 4. "Potentially inaccessible text"

Two issues with no element. They go away with `.mapStyle(.imagery)`, which has no labels, so
they are MapKit's place-name tiles. Not filtered yet.

## 5. Train page at Accessibility XXXL: the stops cannot be reached (app bug, open)

The heading (time and route, the next stop, "Scheduled") fills even the Full panel, and it does
not scroll; the stop list gets a sliver. A rider at this size cannot see the stops. Needs the
heading to scroll away with the stops at large sizes: a layout change to the train page.

Done on the way: `TrainScreen.expectTrain` scrolls the stop list (raising the panel when the
list has no room) instead of counting rows hidden under the tab bar, which the 8 pt list margin
removed. At normal sizes the half panel shows the note first and the stops below it.

## 6. Board audit

Not reached.
