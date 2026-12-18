# Review rules for Bėgiai

Read by the `review` agent (`.claude/agents/review.md`) and by `/code-review`. One list, so the
gate and an ad-hoc review judge a change the same way.

## What counts as a defect

A finding is a defect only if it can make the app wrong for a rider, crash it, leak data, or break
a check. Every finding names `path:line` and shows the evidence (the code, the failing output or
the case that breaks). Drop what you can't show. Style that `swift-format` already checks is not
a finding.

- **high**: wrong train times or positions, a crash, data loss (stars), a test seam in Release,
  a secret in the change
- **medium**: a race, a broken accessibility path, a hard-coded user-facing string, missing tests
  for new logic or a new user flow
- **low**: maintainability and clarity. At most 5 per review, the most useful first.

## Check

- **Correctness first**: logic bugs, wrong times or time zones (the app runs on Lithuanian time
  from a timetable), off-by-one, force unwraps and `try!` on real data
- **Swift 6 concurrency**: data races, main-actor work off the main actor, unstructured `Task`s
  that outlive their view
- **SwiftUI**: modern APIs for iOS 26, state ownership (`@State`/`@Observable`), work in `body`,
  view identity, performance of the map and moving trains
- **Accessibility**: VoiceOver labels, Dynamic Type, identifiers from `A11yID.swift` only
- **Text**: every user-facing string in `Localizable.xcstrings`
- **Tests**: new logic has a unit test, a new user flow has a journey, tests check behaviour,
  not implementation. Also:
  - each new test was seen failing once (before the fix, or with the code broken on purpose);
  - failure messages give the expected and the actual value, not just "failed";
  - journeys wait for a condition (`waitForExistence`, a predicate), never a fixed wait (`sleep`,
    or `XCTWaiter.wait` on an expectation nothing fulfils); the screenshot and recording takes
    (`StoreShotsJourney`, `LiveActivityShots`) pause for animations on purpose;
  - a journey changed to make it pass needs a reason: journeys are the contract, the app changes;
  - a flaky test is a bug: fix it with `/fix-bug`, never pass it by re-running.
- **Time math** (summer-time changes in Vilnius, trips over midnight, positions between
  stations): besides examples, a Swift Testing test with `arguments:` over many generated times
  checks a rule that always holds, such as "a train's position never goes backwards" or
  "a train leaves a station no earlier than it arrives there, and reaches the next station no
  earlier than it left the last one". No property-testing package: generate the cases in the test.
- **Release safety**: the sealed launch and other test seams stay Debug-only
- **The project file** changed only through `xcrun xcodeproj`; no `research/`, `xcuserdata/`,
  build output, `.xcresult` or secrets in the change

## Areas that regressed before

Look harder when a change touches these:

- An `.accessibilityIdentifier` on a container hides the identifiers inside it, and journeys stop
  finding them. Identifiers go on leaf views only.
- A `TimelineView` scheduled from `.now`, or an `onChange` keyed on a clock read in `body`, makes
  each redraw set off the next. The sealed launch's pinned clock hides it.
- Moving between screens or lines uses the native push slide, with the line name sliding along.
  A content swap or a flick is a regression. Reduce Motion and VoiceOver show the line at once.
- The Line Diagram's line pages (`LineDiagramPage`, `update(at:)`, the chips, the page scroll):
  run `script/test.sh formal` (skill `verify-line-pages`).
- The Timetable workflow: re-running its `bundle` job uploads a second `github-pages` artifact.

When the same kind of defect shows up a second time, say so in the finding, and propose a test,
a lint rule or a line here that would stop a third.

## Skip

Generated files: `A11yID.md` (check it with `script/test.sh a11y --check` instead), the project
file's object IDs, `Package.resolved`, string catalog entries Xcode extracted, and anything in
`research/`.
