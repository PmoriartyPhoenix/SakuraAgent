#!/bin/bash
# Works out which features a build includes, from the lists in BuildFeatures/vN.features.
#
#   Scripts/build-features.sh                 print the inventory (all features, built by default)
#   Scripts/build-features.sh --version N     print the xcodebuild settings for a version-N build
#   Scripts/build-features.sh --check         validate the lists
#
# A version-N build includes every feature listed in v1...vN plus everything those features
# require, even from a later version. Without --version, every feature is built.
# BUILD_FEATURES_DIR overrides where the lists are read from (used by the self-test).
set -euo pipefail

dir="${BUILD_FEATURES_DIR:-$(cd "$(dirname "$0")/.." && pwd)/BuildFeatures}"
mode="inventory"
version=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) mode="settings"; version="${2:?--version needs a number}"; shift 2 ;;
    --check) mode="check"; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
case "$version" in ''|*[!0-9]*) [ "$mode" = settings ] && { echo "version must be a number" >&2; exit 2; } ;; esac

files=$(ls "$dir"/v*.features 2>/dev/null || true)
[ -n "$files" ] || { echo "no v*.features files in $dir" >&2; exit 1; }

root="${BUILD_FEATURES_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"

# shellcheck disable=SC2086
resolved=$(awk -v mode="$mode" -v want="${version:-0}" '
function fail(message) { print "error: " message > "/dev/stderr"; failed = 1; exit 1 }
FNR == 1 {
  fileVersion = FILENAME; sub(/.*\/v/, "", fileVersion); sub(/\.features$/, "", fileVersion)
  if (fileVersion !~ /^[0-9]+$/) fail(FILENAME ": file name must be vN.features")
  current = ""
}
/^[[:space:]]*(#|$)/ { next }
{
  key = $1; value = $0; sub(/^[^[:space:]]+[[:space:]]*/, "", value); sub(/[[:space:]]+$/, "", value)
  if (key == "feature") {
    if (value == "" || value ~ /[[:space:]]/) fail(FILENAME ":" FNR ": feature needs one name")
    if (value in version) fail("feature " value " is listed twice")
    current = value; version[current] = fileVersion + 0; order[++count] = current; next
  }
  if (current == "") fail(FILENAME ":" FNR ": " key " comes before any feature")
  if (key == "description") description[current] = value
  else if (key == "flag") { if (value !~ /^[A-Z][A-Z0-9_]*$/) fail(current ": flag must be UPPER_SNAKE"); flag[current] = value }
  else if (key == "requires") requires[current] = requires[current] " " value
  else if (key == "exclude") excludes[current] = excludes[current] "\n" value
  else if (key == "exclude-dir") excludes[current] = excludes[current] "\nDIR:" value
  else fail(FILENAME ":" FNR ": unknown key " key)
}
END {
  if (failed) exit 1
  for (i = 1; i <= count; i++) {
    n = split(requires[order[i]], parts, " ")
    for (j = 1; j <= n; j++) if (!(parts[j] in version)) fail(order[i] " requires unknown feature " parts[j])
  }
  if (mode == "check") { print "ok: " count " features"; exit 0 }
  for (i = 1; i <= count; i++) included[order[i]] = (mode == "inventory") ? 1 : (version[order[i]] <= want)
  do {
    changed = 0
    for (i = 1; i <= count; i++) if (included[order[i]]) {
      n = split(requires[order[i]], parts, " ")
      for (j = 1; j <= n; j++) if (!included[parts[j]]) { included[parts[j]] = 1; changed = 1 }
    }
  } while (changed)
  if (mode == "inventory") {
    for (i = 1; i <= count; i++) printf "v%d  %-14s %s\n", version[order[i]], order[i], description[order[i]]
    exit 0
  }
  patterns = "*.md *.sh .swiftlint.yml"; conditions = "$(inherited)"
  for (i = 1; i <= count; i++) if (!included[order[i]]) {
    if (flag[order[i]] != "") conditions = conditions " NO_" flag[order[i]]
    n = split(excludes[order[i]], lines, "\n")
    for (j = 1; j <= n; j++) {
      if (lines[j] == "") continue
      if (lines[j] ~ /^DIR:/) print "DIR " substr(lines[j], 5)
      else patterns = patterns " " lines[j]
    }
  }
  print "EXCLUDED_SOURCE_FILE_NAMES=" patterns
  print "SWIFT_ACTIVE_COMPILATION_CONDITIONS=" conditions
}' $files
)

# Xcode matches excluded patterns against file names reliably, but not against folders, so a folder
# listed with `exclude-dir` becomes the names of the files inside it. A name that also exists
# outside the folder would exclude that file too, so it is an error.
excludedDirs=()
while IFS= read -r line; do
  case "$line" in DIR\ *) excludedDirs+=("${line#DIR }") ;; esac
done <<< "$resolved"
names=""
for folder in ${excludedDirs[@]+"${excludedDirs[@]}"}; do
  [ -d "$root/$folder" ] || { echo "error: exclude-dir $folder is not a folder under $root" >&2; exit 1; }
  while IFS= read -r file; do
    name=$(basename "$file")
    elsewhere=$(find "$root" -name "$name" -not -path "$root/$folder/*" -not -path "$root/build/*" -not -path "*/.git/*" -not -path "*/DerivedData/*" 2>/dev/null | head -1)
    if [ -n "$elsewhere" ]; then
      echo "error: $folder/.../$name has the same name as ${elsewhere#$root/}; rename one so excluding the folder does not drop both" >&2
      exit 1
    fi
    names="$names $name"
  done < <(find "$root/$folder" -type f -not -name ".DS_Store")
done
while IFS= read -r line; do
  case "$line" in
    DIR\ *) ;;
    EXCLUDED_SOURCE_FILE_NAMES=*) echo "$line$names" ;;
    *) echo "$line" ;;
  esac
done <<< "$resolved"
