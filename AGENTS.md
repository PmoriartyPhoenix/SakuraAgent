# AGENTS.md

Instructions for coding agents working in this repository.

## Packaging a release

When asked to "package the release" (or build the DMG / cut a release), run
the release script from the repository root. Do not hand-roll `xcodebuild` or
`hdiutil` commands.

```sh
Scripts/release.sh                # build Release, create the DMG, checksum, and tag vX.Y.Z locally
Scripts/release.sh --publish      # additionally tag and publish a GitHub release
Scripts/release.sh --skip-build   # reuse an existing DMG in build/
```

- **Do not publish unless explicitly asked.** Plain `Scripts/release.sh`
  stays local. `--publish` pushes a tag and creates a public GitHub release,
  so confirm with the user first. It requires an authenticated `gh` and a
  clean working tree.
- **Version:** `<major>.<minor>.<build>`. Major.minor come from
  `MARKETING_VERSION` in the Xcode project; the patch slot is the build
  number, which defaults to the git commit count (`git rev-list --count HEAD`).
  Override with `BUILD_NUMBER=n Scripts/release.sh`. The script passes these
  to `xcodebuild` as overrides and does not modify the project file. To bump
  major/minor, change `MARKETING_VERSION` in the project.
- **Tagging:** every run creates an annotated local git tag `v<version>` on
  HEAD (errors if that tag already exists on a different commit). The tag is
  only pushed by `--publish`.
- **Output** (in the gitignored `build/`):
  `SakuraAgent-<version>.dmg` and `SakuraAgent-<version>.dmg.sha256`. Older
  DMGs and checksums in `build/` are deleted once the new one is made.
- **Release notes:** `SakuraAgent/Docs/Release-Notes/v<version>.md` is used
  for `--publish` if it exists; otherwise GitHub auto-generates notes.
- **DMG layout:** the app, an `Applications` shortcut, and an arrow
  background (`Scripts/make-dmg-background.swift`), styled via Finder
  AppleScript. This needs Automation permission for Finder (System Settings >
  Privacy & Security > Automation) and a logged-in GUI session; the script
  fails loudly if styling fails.
- **Signing:** ad-hoc (no Developer ID), so other Macs show a Gatekeeper
  warning on first launch.
- A clean Release build takes over an hour; incremental builds are quick.
  Run the script in the background and poll the log rather than blocking on
  it. `hdiutil` may need to run outside a command sandbox.

## Coding rules

The coding standards live in `SakuraAgent/AGENTS.md`. In particular: after every build, check the
issue list and fix all warnings and errors in project code before moving on (standard 8).

## Other scripts

See the table in `README.md` under "Building".

## Build options (versions)

Features are grouped into versions in `BuildFeatures/vN.features`; the default build includes all of
them. `SakuraAgent/Scripts/build.sh --version N` builds versions 1...N plus anything they `requires`.
When you add a feature or a new file to a feature:

- Put the feature's code in its own folder and list it, its resources and its test files under
  `exclude-dir` lines in the feature's block (folders relative to the repo root; the script excludes
  the file names inside them, so names must be unique, and every test for the feature lives in the
  feature's test folder, e.g. `SakuraAgentTests/Music`).
- Wrap code outside the feature that uses it in `#if !NO_<FLAG>` ... `#endif`.
- Run `Scripts/build-features.sh --check`, then build both the default and `--version <lower>`.

See "Build options" in `README.md` for the file format.
