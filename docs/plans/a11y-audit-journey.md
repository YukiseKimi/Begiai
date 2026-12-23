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
- [x] 3. Contrast: prompt, "Scheduled", star and line subtitle; rows the list cuts are left out
- [x] 4. "Potentially inaccessible text": probably MapKit's place names. An expected failure, in a
      test of its own
- [x] 5. Train page at AX XXXL: the stop list, then the train audit
- [x] 6. Board audit
- [x] 7. Low review findings
- [x] 8. Verify: the touched journeys pass on 27.2, 27.3 and the open Duo (27.3), with the place-name
      test an expected failure. The four train and board audits passed 5 of 5 on 27.2 and on 27.3,
      the stops audit on the Rīga train 10 of 10, the Duo's map audit 5 of 5. Not run: iOS 26.3,
      26.4, 26.5 and 27.0 (the user chose to merge without them; run them before the next
      TestFlight build). Looked at by hand on 27.2 and the open Duo: the stops at the largest text,
      the page at normal size, and a text-size change while the page is open
- [x] 9. Flaky: `testTheStopsAreInReachAtTheLargestText` (see section 8)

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
Vilnius" (new key; `lt` is a draft to review) in place of "Standing at a station".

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

A row the panel cuts at its bottom edge is flagged, at first unnamed. Found by bisection (hiding
the count names it: "Vilnius – Kaunas", frame 760–946 in a panel that ends at 791). The audit
measures the cut-off part, which is not drawn. Also fixed on the way: the line list reached
83 pt past the panel under the tab bar (a list touching the safe-area edge grows into it);
`LinePanel` gives the content an 8 pt bottom margin. Lowering the panel to Small does not
help: at this text size the small panel also cuts the search field.

## 4. "Potentially inaccessible text"

Two issues with no element. They go away with `.mapStyle(.imagery)`, which has no labels, so
they are probably MapKit's place-name tiles (not proven). "Text clipped" with no element goes away with them.

**Built:** `testTheMapHasNoTextOutOfVoiceOversReach` holds these two checks. The user chose
(2026-12-23) to mark it as a strict expected failure: only these two issue types, only with no
element; an issue that names one, or no issue at all, fails for real. Cost: an unnamed issue in the
app's own text at half height would pass as expected. Rejected: a filter, which would also stay
silent once MapKit no longer needs it. The audit waits for the picture to hold still, as without
the place names drawn there is nothing to find. The rest of the map's audit is a test of its own,
and at full panel height it runs every check.

**On the open Duo** the audit finds neither issue, although the map draws place names there too. So
the cause is less certain than it looks on the iPhone. The map's audit runs every check on the Duo,
and the place-name test is skipped there.

**The cut rows:** contrast is now audited first and alone. The other checks change the text size,
and after that the audit names no element or gives a moved frame. With names and frames, the test
leaves out only a contrast issue of a text in a list whose frame reaches past that list's edge.
The map is audited again at full height, where whole rows show. Rejected: leaving out every
unnamed contrast issue, which hid "Scheduled" before.

## 5. Train page at Accessibility XXXL: the stops cannot be reached (app bug)

The heading (time and route, the next stop, "Scheduled") fills even the Full panel, and it does
not scroll; the stop list gets a sliver. A rider at this size cannot see the stops.

**Do:** at the accessibility text sizes the heading becomes the first row of the stop list and
scrolls away with it; Back and Follow stay fixed. The list then opens on the heading, which says
where the train is, not on the train's stop. Normal sizes do not change.

**Rejected:** capping the heading's text size (the audit flags a cap, and it takes away the size
the rider chose); scrolling the heading at every size (changes the page for everyone).

**Built:** `MapTab.factsScroll` is set as a page opens and does not go back while it is read: when
the heading moved at the size limit, the audit (which changes the size) called the title and
"Scheduled" clipped and "partially unsupported". Also, at the accessibility sizes only:
- The panel is solid, on the phone and in the Duo's column. Black
  text over the glass measured 19:1 but was flagged where the map's colour changes behind it; a
  solid panel cleared it. Rejected: solid at every size (a new look).
- A stop's time goes under its name, which broke mid-word ("Panevė-žys").

At every size: the train page's grey text and chevron use `quietText`, and the symbols of the
notices link and the facts take the colour of their words (the blue one was 3.2:1).

**Tests:** the audit journey is split by screen and state: the map (and its place names), the
train page (as it opens, and at its stops) and the board (as it opens, and scrolled), so one red no
longer hides the others and each stays well under the 2-minute limit for a test.

Done on the way: `TrainScreen.expectTrain` scrolls the stop list (raising the panel when the
list has no room) instead of counting rows hidden under the tab bar, which the 8 pt list margin
removed. At normal sizes the half panel shows the note first and the stops below it.

## 6. Board audit

Back was capped text ("partially unsupported"): it shows its symbol alone at the accessibility
sizes, as on the train page. The dim amber is `LEDBoard.dimAmber` (0.7), for the minutes and
"Tomorrow". The High Contrast step had never run: ⓘ is covered by a full panel, so High
Contrast has a test of its own, from the map.

## 7. Low findings from the review of PR 33

- `TrainsMap`: a chosen station under a standing train lost its thicker ring at country zoom.
- `TrainScreen.expectTrain`: wait a moment for the stops before it scrolls.
- `QuietText`: darker with Increase Contrast.

## 8. The flaky stops audit

"Dynamic Type font sizes are partially unsupported", with no element, in about 1 of 6 runs on the
Rīga – Vilnius train. The journey opens whichever train it finds first, so most runs missed it.

**Cause:** the audit changes the text size to see the text grow. A `List` then makes its rows anew,
and the audit reports text it can't find again. The text does grow. Measured on iOS 27.3 with the
stops in sight before each audit: the list failed 4 of 5, the same rows in a stack 0 of 10.

**Built:** where the heading scrolls with the stops (accessibility sizes only), `StopList` is a
`ScrollView` with a stack. Normal sizes keep the `List`, so they look the same. `TrainScreen` counts
the stops in sight, as a stack also holds those scrolled away. Rejected: leaving out these audit
types for the stops (hides text that really doesn't grow); a stack at every size (a new look).

Ruled out on the way, each by hiding it: MapKit's place names, a line cut by the header, the
notices link, accents in names, the tab bar's titles, the line's colour marks.

Two simulators at once push the load over 100 on this Mac, and then journeys also fail on the
2-minute limit or a late page. Run one at a time.
