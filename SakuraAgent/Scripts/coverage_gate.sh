#!/bin/bash
# Fails if any Swift file touched vs $BASE_REF has under 90% line coverage,
# per the "90% coverage on touched files" coding standard (AGENTS.md).
# Run Scripts/test.sh first to produce the .xcresult bundle this reads.
set -euo pipefail

cd "$(dirname "$0")/../.."

RESULT_BUNDLE="${1:-build/SakuraAgent.xcresult}"
BASE_REF="${BASE_REF:-origin/main}"
THRESHOLD=90

if [ ! -d "$RESULT_BUNDLE" ]; then
  echo "error: no result bundle at $RESULT_BUNDLE — run Scripts/test.sh first" >&2
  exit 1
fi

touched_files=()
while IFS= read -r line; do
  [ -n "$line" ] && touched_files+=("$line")
done < <(git diff --name-only "$BASE_REF"...HEAD -- '*.swift' | grep -v 'Tests/' || true)

if [ ${#touched_files[@]} -eq 0 ]; then
  echo "No touched Swift files vs $BASE_REF; nothing to gate."
  exit 0
fi

coverage_json=$(xcrun xccov view --report --json "$RESULT_BUNDLE")

failed=0
for file in "${touched_files[@]}"; do
  file_name=$(basename "$file")
  percent=$(echo "$coverage_json" | python3 -c "
import json, sys
data = json.load(sys.stdin)
target_name = sys.argv[1]
for target in data.get('targets', []):
    for f in target.get('files', []):
        if f.get('name') == target_name:
            print(f.get('lineCoverage', 0) * 100)
            sys.exit(0)
print('-1')
" "$file_name")

  if [ "$percent" = "-1" ]; then
    echo "warning: $file not found in coverage report (no executable lines, or not yet linked into a target) — skipping"
    continue
  fi

  printf 'coverage: %-60s %.1f%%\n' "$file" "$percent"

  below=$(python3 -c "print(1 if $percent < $THRESHOLD else 0)")
  if [ "$below" = "1" ]; then
    echo "FAIL: $file is below ${THRESHOLD}% coverage"
    failed=1
  fi
done

if [ "$failed" = "1" ]; then
  echo "Coverage gate failed: one or more touched files are under ${THRESHOLD}%."
  exit 1
fi

echo "Coverage gate passed: all touched files meet ${THRESHOLD}%."
