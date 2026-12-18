---
name: testflight
description: Get Bėgiai ready for a TestFlight build - raise the build number, check the lanes, and hand the archive and upload to the user. Use when the user asks for a TestFlight build, a beta build or a new build number.
---

1. Work in the main checkout (the repo root), on `main`, pulled with `git pull --ff-only`: Xcode
   archives that checkout.
2. Run `script/test.sh check`. On `RED`, stop and report each failure.
3. Raise the build number, once, at the project level, so the app and the widget extension stay
   in step:
   ```bash
   xcrun xcodeproj setting set -P Begiai.xcodeproj CURRENT_PROJECT_VERSION <n>
   ```
   `<n>` is one more than the build number of the last TestFlight build.
4. Commit only if the user asks: on a new branch, with a subject such as "Set the build number to <n>
   for TestFlight", then open a PR (`main` is protected).
5. Tell the user the build is ready to archive. The user archives and uploads from Xcode: wait for
   their go-ahead before any step that uploads.
