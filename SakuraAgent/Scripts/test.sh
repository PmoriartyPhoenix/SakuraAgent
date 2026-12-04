#!/bin/bash
# Runs the SakuraAgentTests unit test target with code coverage enabled.
# Writes an .xcresult bundle that coverage_gate.sh reads afterward.
set -euo pipefail

cd "$(dirname "$0")/../.."

RESULT_BUNDLE="build/SakuraAgent.xcresult"
rm -rf "$RESULT_BUNDLE"
mkdir -p build

xcodebuild test \
  -project SakuraAgent.xcodeproj \
  -scheme SakuraAgent \
  -destination 'platform=macOS,arch=arm64' \
  -enableCodeCoverage YES \
  -resultBundlePath "$RESULT_BUNDLE" \
  -skipPackagePluginValidation \
  -skipMacroValidation \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64

echo "Result bundle written to $RESULT_BUNDLE"
