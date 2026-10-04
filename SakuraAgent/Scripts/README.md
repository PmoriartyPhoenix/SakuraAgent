# Scripts

- `build.sh` — builds the app for macOS.
- `test.sh` — runs the unit test target with code coverage enabled, writing a `.xcresult` bundle to `build/`.
- `coverage_gate.sh` — reads that `.xcresult` bundle and fails if any Swift file changed vs `origin/main` has under 90% line coverage.
- `package.sh` — archives the app (ad-hoc signed; real Developer ID signing and notarization are an open decision for Phase 9 of the plan).
- `lint.sh` — runs SwiftLint against `.swiftlint.yml`.

All scripts `cd` to the Xcode project root themselves, so they can be run from anywhere.
