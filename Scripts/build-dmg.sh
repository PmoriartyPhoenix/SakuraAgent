#!/bin/sh
#
# Builds a Release configuration of SakuraAgent and packages it into a
# drag-to-install DMG. Ad-hoc signed (CODE_SIGN_IDENTITY="-") since there's
# no Developer ID in this machine's keychain — fine for running on this
# Mac, since a locally-built app carries no quarantine flag. Output lands
# in build/, which is already gitignored.
#
# Usage: [BUILD_NUMBER=n] Scripts/build-dmg.sh   (use Scripts/release.sh for the full release flow)

set -eu

cd "$(dirname "$0")/.."

PROJECT="SakuraAgent.xcodeproj"
SCHEME="SakuraAgent"
APP_NAME="SakuraAgent"
BUILD_DIR="build"
DERIVED_DATA_DIR="$BUILD_DIR/DerivedData"
RELEASE_APP="$DERIVED_DATA_DIR/Build/Products/Release/$APP_NAME.app"
STAGING_DIR="$BUILD_DIR/dmg-staging"

# Version is <major>.<minor>.<build>: major.minor come from MARKETING_VERSION in
# the project; the patch slot is the build number (git commit count, so it is
# monotonic and reproducible; override with BUILD_NUMBER=n). The project file
# is not modified: values are passed to xcodebuild as overrides.
BASE_VERSION=$(grep -m1 'MARKETING_VERSION = ' SakuraAgent.xcodeproj/project.pbxproj | sed 's/.*= *//; s/;.*//')
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD)}"
RELEASE_VERSION="$(echo "$BASE_VERSION" | cut -d. -f1,2).$BUILD_NUMBER"

echo "==> Building $SCHEME $RELEASE_VERSION (Release)"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA_DIR" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=YES \
  ARCHS=arm64 \
  MARKETING_VERSION="$RELEASE_VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  build

if [ ! -d "$RELEASE_APP" ]; then
  echo "error: expected to find $RELEASE_APP after a successful build" >&2
  exit 1
fi

VERSION=$(defaults read "$(pwd)/$RELEASE_APP/Contents/Info.plist" CFBundleShortVersionString)
DMG_PATH="$BUILD_DIR/$APP_NAME-$VERSION.dmg"

echo "==> Verifying code signature"
codesign --verify --deep --strict "$RELEASE_APP"

echo "==> Packaging $DMG_PATH"
RW_DMG="$BUILD_DIR/$APP_NAME-rw.dmg"
MOUNT_POINT="/Volumes/$APP_NAME"
rm -rf "$STAGING_DIR"
rm -f "$DMG_PATH" "$RW_DMG"
mkdir -p "$STAGING_DIR/.background"
cp -R "$RELEASE_APP" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"
swift "$(pwd)/Scripts/make-dmg-background.swift" "$STAGING_DIR/.background/background.png"

# Detach any stale mount from a previous run.
hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true

# Blank image + ditto: `hdiutil create -srcfolder` hung on this machine.
STAGING_MB=$(du -sm "$STAGING_DIR" | cut -f1)
hdiutil create -size "$((STAGING_MB + 60))m" -fs HFS+ -volname "$APP_NAME" -type UDIF "$RW_DMG" >/dev/null
hdiutil attach "$RW_DMG" -mountpoint "$MOUNT_POINT" -noautoopen >/dev/null
ditto "$STAGING_DIR" "$MOUNT_POINT"
sleep 3  # let Finder register the new volume

# Lay out the Finder window: app on the left, Applications on the right,
# arrow background between them. Needs Automation permission for Finder
# (System Settings > Privacy & Security > Automation).
echo "==> Styling DMG window"
osascript <<OSA || { echo "error: Finder styling failed (grant Automation access to Finder?)" >&2; hdiutil detach "$MOUNT_POINT" -force >/dev/null; exit 1; }
tell application "Finder"
  tell disk "$APP_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 800, 520}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:background.png"
    set position of item "$APP_NAME.app" of container window to {150, 190}
    set position of item "Applications" of container window to {450, 190}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
OSA

sync
sleep 2
hdiutil detach "$MOUNT_POINT" >/dev/null
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH" >/dev/null
rm -f "$RW_DMG"
rm -rf "$STAGING_DIR"
hdiutil verify "$DMG_PATH" >/dev/null

echo "==> Done: $DMG_PATH"
echo "    Double-click it, then drag $APP_NAME.app onto the Applications shortcut."
