#!/bin/bash
# Self-test for Scripts/build-features.sh, using small made-up lists.
set -uo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
failures=0
expect() { # description, expected-substring, actual
  if [[ "$3" == *"$2"* ]]; then echo "ok   $1"; else echo "FAIL $1: wanted '$2' in '$3'"; failures=$((failures + 1)); fi
}
refuse() { # description, expected-substring, actual
  if [[ "$3" != *"$2"* ]]; then echo "ok   $1"; else echo "FAIL $1: did not want '$2' in '$3'"; failures=$((failures + 1)); fi
}
export BUILD_FEATURES_DIR="$tmp"
cat > "$tmp/v1.features" <<'L'
feature base
feature shared
flag SHARED
exclude Shared/*
L
cat > "$tmp/v2.features" <<'L'
feature two
flag TWO
exclude Two/*
feature needsshared
flag NEEDS
requires shared
exclude Needs/*
L
cat > "$tmp/v3.features" <<'L'
feature three
flag THREE
requires two
exclude Three/*
L
out=$(Scripts/build-features.sh --version 1)
expect "version 1 leaves out later features" "NO_TWO" "$out"
expect "version 1 leaves out version 3" "Three/*" "$out"
refuse "a version 1 feature is kept" "Shared/*" "$out"
out=$(Scripts/build-features.sh --version 2)
refuse "version 2 includes its own features" "NO_TWO" "$out"
expect "version 2 leaves out version 3" "NO_THREE" "$out"
cat > "$tmp/v1.features" <<'L'
feature base
requires three
feature shared
L
out=$(Scripts/build-features.sh --version 1)
refuse "an older version can require a newer feature" "NO_THREE" "$out"
refuse "and that feature's own requirement comes along" "NO_TWO" "$out"
expect "other features stay out" "NO_NEEDS" "$out"
expect "the default inventory lists everything" "three" "$(Scripts/build-features.sh)"
printf 'feature broken\nrequires missing\n' > "$tmp/v4.features"
expect "an unknown requirement is an error" "unknown feature missing" "$(Scripts/build-features.sh --check 2>&1)"
rm "$tmp/v4.features"
printf 'feature base\n' > "$tmp/v5.features"
expect "a duplicate feature is an error" "listed twice" "$(Scripts/build-features.sh --check 2>&1)"
mkdir -p "$tmp/root/Feat" "$tmp/root/Other"; touch "$tmp/root/Feat/Alpha.swift" "$tmp/root/Other/Beta.swift"
printf 'feature solo\nflag SOLO\nexclude-dir Feat\n' > "$tmp/v6.features"
rm -f "$tmp/v5.features"; mkdir -p "$tmp/d6"; mv "$tmp/v6.features" "$tmp/d6/v1.features"
export BUILD_FEATURES_ROOT="$tmp/root"
out=$(BUILD_FEATURES_DIR="$tmp/d6" Scripts/build-features.sh --version 0 2>&1)
expect "an excluded folder becomes its file names" "Alpha.swift" "$out"
refuse "files outside the folder are kept" "Beta.swift" "$out"
touch "$tmp/root/Other/Alpha.swift"
expect "a duplicate file name is an error" "same name" "$(BUILD_FEATURES_DIR="$tmp/d6" Scripts/build-features.sh --version 0 2>&1)"
unset BUILD_FEATURES_ROOT
[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
