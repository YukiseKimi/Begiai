# Bėgiai

An iPhone app (iOS 26+) that shows LTG Link trains in Lithuania, estimated from the timetable.
The plan: https://claude.ai/artifact/3RcnaRccg9rgC57r8D9Wek. The research report and the
prototypes are in `research/`, which git ignores.

## Layout

- `Begiai/` the app. `App/` the launch and root view, `Features/<Screen>/` one folder per screen
  (Map, Board, LineDiagram, Train, Follow, About, Welcome), `Shared/` views used by more than one
  screen, `Testing/` the hermetic launch. Text lives in `Begiai/Localizable.xcstrings`.
- `BegiaiKit/` the logic package, by domain: `Timetable/`, `Motion/`, `Lines/`, `Follow/`,
  `Stars/`, `Support/`. `TimetableTests/` mirrors those folders. Its tests run headless.
- `BegiaiUITests/` the journeys, through screen helpers in `Support/Screens/`.
- `Begiai/A11yID.swift` the identifier registry; `A11yID.md` is generated from it.
- Change the Xcode project with `xcrun xcodeproj`, never by hand. The scheme is hand-written.

## Tests

`script/test.sh <lane>` is the one way to run tests. Each lane prints `GREEN …`, or `RED`
with each failure and a `rerun:` line.

| Lane | What | Limit |
| --- | --- | --- |
| `unit [--area <id>]` | `swift test` in BegiaiKit, headless | 90 s (tests take ~1 s) |
| `journey [<Journey>[/<test>] ...] [--no-build]` | UI journeys on `$BEGIAI_SIM` (a simulator UDID) | 900 s (one journey ~20–30 s; all 44 took up to 760 s, in two groups) |
| `build` | Release, unsigned; fails if the Release app allows a sealed launch | 15 min |
| `a11y [--check]` | writes or checks `A11yID.md` | — |
| `format` | `swift-format lint --strict` on the Swift folders | — |
| `formal` | TLA+ models in `Verification/`, model-checked with TLC; needs Java (`brew install openjdk`). Skill: `verify-line-pages` | a few s |
| `check` | format, a11y check, unit, build: run before each commit | — |
| `all` | check, then journey | — |

Areas and their unit targets and journeys: `TestPlans/areas.json`.
The runtimes and devices the journeys run on: its `matrix`, with the Xcode in `xcode`. Run the
Duo open. Older iOS 26 runtimes are not tested; the deployment target stays iOS 26.0. CI runs
no journeys. Where storekitd does not keep the test session (26.3–26.5 with Xcode 27.2), the tip
test skips and says why, so check a tip on iOS 26 by hand before a release (on a device, or a
runtime where StoreKit testing works).
The sealed launch (`--sealed --reset --now <ISO time>`) works only when the Info.plist key
`BegiaiSealedLaunch` is `YES` (Debug). It pins the clock and keeps the stars in a temporary folder; `--reset` empties that folder.

Another session may be running journeys. `script/test.sh` then prints `BUSY test run <pid>`
and runs nothing: wait for that run (if a loop of groups started it, wait for the loop), never
stop it. To check a journey for flakiness, use `/journey-repeat`.

## Conventions

- When you offer numbered options, give each a one-line recommendation and keep the numbers
  stable, so a reply such as "push 1, drop 3" is clear.
- Sessions work in several worktrees at once. The main checkout is the repo root, not
  `.claude/worktrees/*`, and a worktree does not have its uncommitted fixes. Before you rely on
  a fix or edit a shared file, check the main checkout's `git status` and `git log --oneline -3`.
- Moving between screens or train lines uses the native iOS push slide: the whole screen moves
  with the finger, and the line name in the header slides with it. Do not swap content with a
  flick. With Reduce Motion or VoiceOver on, a chosen line shows at once, without the slide.

## Gotcha

An `.accessibilityIdentifier` on a container replaces the identifiers of the views inside it,
so journeys stop finding them. Put identifiers on leaf views only.

Xcode builds whatever branch the main checkout is on, and the phone keeps its old install.
Before asking for a test on the iPhone, check the main checkout is on the branch with the
change, say which commit to test, and ask the user to reinstall.

In a `TimelineView`, start the schedule from a fixed date, not `.now`, and key an `onChange` on
`context.date`, not on a clock read in `body`: otherwise each redraw sets off the next. The sealed
launch's pinned clock hides this; a journey with `speed: 1` shows it.

When the Timetable workflow fails in its `deploy` job, re-run only the failed job
(`gh run rerun <id> --failed`). Re-running the `bundle` job uploads a second `github-pages`
artifact, and `deploy` then stops on "Multiple artifacts": start a new run instead
(`gh workflow run timetable.yml`).

## Release

- After a PR is merged, pull `main` into the main checkout (the repo root, not a worktree) with
  `git pull --ff-only`, since that is the checkout Xcode builds. Leave its uncommitted files alone.
- For a TestFlight build, raise the build number with
  `xcrun xcodeproj setting set -P Begiai.xcodeproj CURRENT_PROJECT_VERSION <n>`. It is set once,
  at the project level, so the app and the widget extension stay in step. The user archives and
  uploads from Xcode; wait for their go-ahead before any step that uploads.
