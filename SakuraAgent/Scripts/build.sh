#!/bin/bash
# Builds SakuraAgent for macOS. Ad-hoc signed so it runs without a Developer ID
# certificate in the keychain (CI and fresh checkouts have none); the real
# signing/notarization decision is deferred to Phase 9 of the plan.
set -euo pipefail

cd "$(dirname "$0")/../.."

xcodebuild build \
  -project SakuraAgent.xcodeproj \
  -scheme SakuraAgent \
  -destination 'platform=macOS,arch=arm64' \
  -skipPackagePluginValidation \
  -skipMacroValidation \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64
