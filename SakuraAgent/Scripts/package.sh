#!/bin/bash
# Archives SakuraAgent. Ad-hoc signed for now — Developer ID signing and
# notarization are an open decision for Phase 9 of the plan, not Phase 0.
set -euo pipefail

cd "$(dirname "$0")/../.."

ARCHIVE_PATH="build/SakuraAgent.xcarchive"
rm -rf "$ARCHIVE_PATH"
mkdir -p build

xcodebuild archive \
  -project SakuraAgent.xcodeproj \
  -scheme SakuraAgent \
  -archivePath "$ARCHIVE_PATH" \
  -destination 'generic/platform=macOS' \
  -skipPackagePluginValidation \
  -skipMacroValidation \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64

echo "Archived to $ARCHIVE_PATH"
echo "NOTE: .dmg export, Developer ID signing, and notarization are not yet set up — see Phase 9 of Docs/Architecture/SakuraAgent-Application-Plan.md."
