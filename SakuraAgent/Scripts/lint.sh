#!/bin/bash
# Runs SwiftLint against the repo's .swiftlint.yml.
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v swiftlint >/dev/null 2>&1; then
  echo "error: swiftlint not found on PATH. Install with 'brew install swiftlint'." >&2
  exit 1
fi

swiftlint lint --config .swiftlint.yml
