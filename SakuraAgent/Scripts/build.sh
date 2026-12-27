#!/bin/bash
# Builds SakuraAgent for macOS. Ad-hoc signed so it runs without a Developer ID
# certificate in the keychain (CI and fresh checkouts have none); the real
# signing/notarization decision is deferred to Phase 9 of the plan.
#
#   build.sh               build every feature (the default)
#   build.sh --version N   build only the features of versions 1...N and what they require
#                          (see "Build options" in README.md; lists live in BuildFeatures/)
#   BUILD_ACTION=build-for-testing build.sh --version N   compile the tests too
set -euo pipefail

cd "$(dirname "$0")/../.."

featureSettings=()
derivedData=()
if [ "${1:-}" = "--version" ]; then
  while IFS= read -r line; do featureSettings+=("$line"); done < <(Scripts/build-features.sh --version "${2:?--version needs a number}")
  # A version build gets its own build folder, so it never reuses (or leaves behind) the full build's products.
  derivedData=(-derivedDataPath "build/DerivedData-v${2}")
fi

xcodebuild "${BUILD_ACTION:-build}" \
  -project SakuraAgent.xcodeproj \
  -scheme SakuraAgent \
  -destination 'platform=macOS,arch=arm64' \
  -skipPackagePluginValidation \
  -skipMacroValidation \
  ${derivedData[@]+"${derivedData[@]}"} \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 \
  ${featureSettings[@]+"${featureSettings[@]}"}
