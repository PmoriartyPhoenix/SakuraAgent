#!/bin/sh
#
# Builds a Release configuration of SakuraAgent and packages it into a
# drag-to-install DMG. Ad-hoc signed (CODE_SIGN_IDENTITY="-") since there's
# no Developer ID in this machine's keychain — fine for running on this
# Mac, since a locally-built app carries no quarantine flag. Output lands
# in build/, which is already gitignored.
#
# Usage: Scripts/build-dmg.sh

set -eu

cd "$(dirname "$0")/.."

PROJECT="SakuraAgent.xcodeproj"
SCHEME="SakuraAgent"
APP_NAME="SakuraAgent"
BUILD_DIR="build"
DERIVED_DATA_DIR="$BUILD_DIR/DerivedData"
RELEASE_APP="$DERIVED_DATA_DIR/Build/Products/Release/$APP_NAME.app"
STAGING_DIR="$BUILD_DIR/dmg-staging"

echo "==> Building $SCHEME (Release)"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA_DIR" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=YES \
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
rm -rf "$STAGING_DIR"
rm -f "$DMG_PATH"
mkdir -p "$STAGING_DIR"
cp -R "$RELEASE_APP" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
rm -rf "$STAGING_DIR"

echo "==> Done: $DMG_PATH"
echo "    Double-click it, then drag $APP_NAME.app onto the Applications shortcut."
