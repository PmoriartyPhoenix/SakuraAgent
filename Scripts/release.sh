#!/bin/sh
#
# Full release flow: build Release, package the drag-to-install DMG, write a
# SHA-256 checksum, and (only with --publish) tag and publish a GitHub release.
#
# Usage:
#   Scripts/release.sh                 build + package + checksum + local tag vX.Y.Z (nothing leaves this Mac)
#   Scripts/release.sh --publish       also push the tag and create a GitHub release
#   Scripts/release.sh --skip-build    reuse an existing build/SakuraAgent-<version>.dmg
#
# The version is <major>.<minor>.<build number> (see build-dmg.sh); it is read from
# the built app's CFBundleShortVersionString. Release notes come from
# SakuraAgent/Docs/Release-Notes/v<version>.md if present, else are auto-generated.
# Older DMGs (and checksums) in build/ are deleted once the new one is made.
# Requires: Xcode, gh (authenticated) for --publish.

set -eu

cd "$(dirname "$0")/.."

PUBLISH=0
SKIP_BUILD=0
for arg in "$@"; do
  case "$arg" in
    --publish) PUBLISH=1 ;;
    --skip-build) SKIP_BUILD=1 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option $arg" >&2; exit 2 ;;
  esac
done

APP_NAME="SakuraAgent"
BUILD_DIR="build"
INFO_PLIST="$(pwd)/$BUILD_DIR/DerivedData/Build/Products/Release/$APP_NAME.app/Contents/Info.plist"

if [ "$PUBLISH" -eq 1 ]; then
  command -v gh >/dev/null || { echo "error: gh CLI not found" >&2; exit 1; }
  gh auth status >/dev/null 2>&1 || { echo "error: gh is not authenticated (run: gh auth login)" >&2; exit 1; }
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "error: working tree has uncommitted changes; commit or stash before publishing" >&2
    exit 1
  fi
fi

if [ "$SKIP_BUILD" -eq 0 ]; then
  Scripts/build-dmg.sh
fi

VERSION=$(defaults read "$INFO_PLIST" CFBundleShortVersionString)
DMG_PATH="$BUILD_DIR/$APP_NAME-$VERSION.dmg"
[ -f "$DMG_PATH" ] || { echo "error: $DMG_PATH not found" >&2; exit 1; }

echo "==> Checksum"
(cd "$BUILD_DIR" && shasum -a 256 "$APP_NAME-$VERSION.dmg" > "$APP_NAME-$VERSION.dmg.sha256")
cat "$BUILD_DIR/$APP_NAME-$VERSION.dmg.sha256"

# Clean up: remove the DMGs and checksums left in build/ by earlier releases,
# keeping only the one just made.
echo "==> Removing old DMGs"
for old_file in "$BUILD_DIR/$APP_NAME"-*.dmg "$BUILD_DIR/$APP_NAME"-*.dmg.sha256; do
  [ -e "$old_file" ] || continue
  case "$old_file" in
    "$DMG_PATH"|"$DMG_PATH.sha256") ;;
    *) echo "removing $old_file"; rm -f "$old_file" ;;
  esac
done

# Tag the built commit with the version (local only; --publish pushes it).
TAG="v$VERSION"
HEAD_SHA=$(git rev-parse HEAD)
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  if [ "$(git rev-parse "$TAG^{commit}")" != "$HEAD_SHA" ]; then
    echo "error: tag $TAG already exists on a different commit; use a new BUILD_NUMBER" >&2
    exit 1
  fi
else
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "warning: uncommitted changes; $TAG marks HEAD, which does not include them" >&2
  fi
  git tag -a "$TAG" -m "SakuraAgent $VERSION"
fi
echo "==> Tagged $TAG at $(echo "$HEAD_SHA" | cut -c1-7)"

if [ "$PUBLISH" -eq 0 ]; then
  echo "==> Done (not published). Artifact: $DMG_PATH"
  echo "    Re-run with --publish to create the GitHub release."
  exit 0
fi

NOTES="SakuraAgent/Docs/Release-Notes/$TAG.md"

if gh release view "$TAG" >/dev/null 2>&1; then
  echo "error: GitHub release $TAG already exists; bump the version or delete it first" >&2
  exit 1
fi

echo "==> Publishing $TAG to GitHub"
set -- "$TAG" "$DMG_PATH" "$DMG_PATH.sha256" --title "SakuraAgent $VERSION" --verify-tag
if [ -f "$NOTES" ]; then set -- "$@" --notes-file "$NOTES"; else set -- "$@" --generate-notes; fi
git push origin "$TAG"
gh release create "$@"
echo "==> Released $TAG"
