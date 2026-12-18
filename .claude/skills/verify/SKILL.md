---
name: verify
description: Show that a Bėgiai change works in the running app, not only in tests. Build the Debug app, launch it sealed on a simulator at a pinned time, use the changed screen the way a rider does, try one case that should fail or degrade, and keep a screenshot of each as proof. Use before saying a user-facing change is done, and when asked to check, try or demo a change.
---

Tests prove the code; this proves the screen. Report what you did and what you saw, with the
screenshots. A step you could not do is reported as not done, with the reason.

## Before you start (a fresh clone)

- Xcode as in `TestPlans/areas.json` → `xcode`, with the iOS runtimes in its `matrix`.
- `swift-format` on the PATH for `script/test.sh format`; Java (`brew install openjdk`) only for
  `script/test.sh formal`.
- A simulator: `$BEGIAI_SIM` if set, else a booted iPhone from `xcrun simctl list devices booted`.
  Never reuse the simulator of a journey run in progress (`script/test.sh` prints `BUSY` then).

## Steps

1. **Build** the Debug app into a folder of its own, so a journey run's build is not touched:
   ```bash
   SIM=${BEGIAI_SIM:?set BEGIAI_SIM}; DD="$HOME/Library/Caches/Begiai/verify"
   xcodebuild build -quiet -scheme Begiai -configuration Debug -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$DD" 2>&1 | tail -40
   ```
2. **Install and launch sealed**, at a time that shows the change (Lithuanian time, with its offset):
   ```bash
   xcrun simctl install "$SIM" "$DD/Build/Products/Debug-iphonesimulator/Begiai.app"
   xcrun simctl launch --terminate-running-process "$SIM" com.mannychau.begiai --sealed --reset --now 2026-12-18T08:15:00+02:00
   ```
   Other flags: `--welcome` (start on the welcome screen), `--speed <n>` (move the clock faster),
   `--timetable <absolute path>` (another timetable). The sealed launch works only in Debug.
3. **Use the changed part** as a rider would: drive the simulator with MobileBuildMCP
   (`snapshot_ui` to find elements, then `tap`, `swipe`, `type_text`), or the iOS Simulator tool.
   Find elements by the identifiers in `Begiai/A11yID.swift`. Take a screenshot at each state
   that shows the change:
   ```bash
   xcrun simctl io "$SIM" screenshot "<scratchpad>/verify-<what>.png"
   ```
4. **Try one case that should fail or degrade**, the one closest to the change. For example: a
   time with no trains (`--now 2026-12-18T03:00:00+02:00`), the largest text
   (`xcrun simctl ui "$SIM" content_size accessibility-extra-extra-extra-large`), dark mode
   (`xcrun simctl ui "$SIM" appearance dark`), Reduce Motion, or VoiceOver labels in
   `snapshot_ui`. Screenshot it too.
5. **Put the simulator back**: `xcrun simctl ui "$SIM" content_size large` and
   `xcrun simctl ui "$SIM" appearance light`.
6. **Report**: the commit you built, the launch line, each step with its screenshot, and what the
   failing case showed. Send the screenshots to the user.
7. **Turn hand checks into tests**: for each thing you checked by hand that a unit test or a
   journey could check, propose that test (the file, and what it asserts).

The unit, build and journey lanes are still the gate (`script/test.sh check`, then the journeys
of the touched areas). This skill adds the proof that a person would see the change.
