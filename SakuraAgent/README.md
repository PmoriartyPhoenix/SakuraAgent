# SakuraAgent

## Docs

Planning and decision records for SakuraAgent.

- `Architecture/` — the application plan: phases, objectives, risks, and the project structure this repo follows.
- `Decisions/` — package and architecture decisions made while executing the plan (what was tried, what was chosen, and why), per the planning standards in `AGENTS.md`.

## Contents

Application source code, organized by feature per `AGENTS.md`.

- `Features/` — one directory per assistant feature (ServiceStartup, ModelRouting, Language, WebsiteHelper, GeneralHelper, FloatingChecklist, WebSearch, HomeworkHelper). Each phase in `Docs/Architecture/SakuraAgent-Application-Plan.md` adds to one of these.
- `Models/` — shared data types (modes, routing decisions, plan items) used across features.
- `Utilities/` — cross-cutting helpers (process running, logging) with no feature-specific UI.
- `Views/` — shared SwiftUI views used by more than one feature (mode dropdown, language picker, bilingual title).

Empty until Phase 1 adds the first feature.

## Resources

Non-code assets: `Assets.xcassets` and the `Localizable.xcstrings` String Catalog (added in Phase 3) for Japanese/English localization.

## Scripts

- `build.sh` — builds the app for macOS.
- `test.sh` — runs the unit test target with code coverage enabled, writing a `.xcresult` bundle to `build/`.
- `coverage_gate.sh` — reads that `.xcresult` bundle and fails if any Swift file changed vs `origin/main` has under 90% line coverage.
- `package.sh` — archives the app (ad-hoc signed; real Developer ID signing and notarization are an open decision for Phase 9 of the plan).
- `lint.sh` — runs SwiftLint against `.swiftlint.yml`.

All scripts `cd` to the Xcode project root themselves, so they can be run from anywhere.

## SakuraAgentTests

Unit tests for SakuraAgent, using the Swift Testing framework (`import Testing`), mirroring `Contents/`'s feature structure one file per source file. Per `AGENTS.md`: every touched file needs tests, with a 90% coverage target enforced by `Scripts/coverage_gate.sh`.
