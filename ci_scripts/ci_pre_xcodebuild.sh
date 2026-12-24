#!/bin/sh
# Automatic version bump for Xcode Cloud.
#
# Xcode Cloud raises the build number by itself, but not the version (MARKETING_VERSION).
# Once Apple approves a version, that version is closed to new builds, and every later
# upload is refused until someone types a higher version. Before each build, this script
# asks the App Store which version of this app is live. If the project's version is not
# higher than that, it raises the last number for this build only
# (live 1.0.2 -> 1.0.3, live 1.2 -> 1.2.1).
#
# The change is never committed: the repo keeps the version it has, and a version typed
# by hand that is already higher than the live one is always kept as it is.
#
# It never fails a build. Any problem (no network, app not on the App Store yet, an odd
# version) leaves the version as it is.
#
# Turn it off by setting CI_SKIP_VERSION_BUMP=1 in the workflow's environment.
# Xcode Cloud only runs this file when it is in a folder named ci_scripts next to the
# .xcodeproj or .xcworkspace the workflow uses, and it must be executable.

log() { echo "version-bump: $*"; }

valid_version() {
  printf '%s\n' "$1" | grep -Eq '^[0-9]+(\.[0-9]+){0,2}$'
}

# Prints 1 if $1 > $2, 0 if equal, -1 if lower (missing parts count as 0).
compare_versions() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    na = split(a, x, "."); nb = split(b, y, ".")
    for (i = 1; i <= 3; i++) {
      p = (i <= na) ? x[i] + 0 : 0; q = (i <= nb) ? y[i] + 0 : 0
      if (p > q) { print 1; exit } if (p < q) { print -1; exit }
    }
    print 0 }'
}

# 1.0.2 -> 1.0.3, 1.2 -> 1.2.1, 2 -> 2.0.1
next_patch() {
  awk -v v="$1" 'BEGIN { n = split(v, x, "."); for (i = n + 1; i <= 3; i++) x[i] = 0
    printf "%d.%d.%d\n", x[1], x[2], x[3] + 1 }'
}

find_pbxproj() {
  for candidate in "${CI_XCODE_PROJECT:-}" "${CI_PRIMARY_REPOSITORY_PATH:-}/${CI_XCODE_PROJECT:-}"; do
    case "$candidate" in
      *.xcodeproj) [ -f "$candidate/project.pbxproj" ] && { echo "$candidate/project.pbxproj"; return; } ;;
    esac
  done
  script_dir=$(cd "$(dirname "$0")" && pwd)
  find "$(dirname "$script_dir")" -maxdepth 2 -name project.pbxproj -path '*.xcodeproj/*' | head -n 1
}

live_version() {
  entity=""
  [ "${CI_PRODUCT_PLATFORM:-}" = "macOS" ] && entity="&entity=macSoftware"
  url="https://itunes.apple.com/lookup?bundleId=$1&country=${CI_VERSION_BUMP_COUNTRY:-us}$entity"
  if [ -n "${CI_VERSION_BUMP_LOOKUP_FILE:-}" ]; then
    json=$(cat "$CI_VERSION_BUMP_LOOKUP_FILE")   # used by the tests only
  else
    json=$(curl -fsS --max-time 20 --retry 2 "$url") || return 1
  fi
  printf '%s' "$json" | grep -o '"version": *"[^"]*"' | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/'
}

main() {
  if [ "${CI_SKIP_VERSION_BUMP:-}" = "1" ]; then log "off (CI_SKIP_VERSION_BUMP=1)"; return 0; fi

  pbx=$(find_pbxproj)
  if [ -z "$pbx" ] || [ ! -f "$pbx" ]; then log "no project file found, leaving the version alone"; return 0; fi

  current=$(grep -o 'MARKETING_VERSION = "*[^";]*"*;' "$pbx" | sed 's/.*= "*\([^";]*\)"*;/\1/' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)
  if ! valid_version "$current"; then log "project version '$current' isn't plain numbers, leaving it alone"; return 0; fi

  bundle_id="${CI_BUNDLE_ID:-}"
  if [ -z "$bundle_id" ]; then
    bundle_id=$(grep -o 'PRODUCT_BUNDLE_IDENTIFIER = "*[^";]*"*;' "$pbx" | sed 's/.*= "*\([^";]*\)"*;/\1/' | awk '{ print length, $0 }' | sort -n | head -n 1 | cut -d' ' -f2)
  fi
  if [ -z "$bundle_id" ]; then log "no bundle ID, leaving $current alone"; return 0; fi

  live=$(live_version "$bundle_id")
  if [ -z "$live" ]; then log "$bundle_id has no live App Store version (or the lookup failed), building $current"; return 0; fi
  if ! valid_version "$live"; then log "live version '$live' isn't plain numbers, building $current"; return 0; fi

  if [ "$(compare_versions "$current" "$live")" = "1" ]; then
    log "project $current is newer than live $live, building $current"
    return 0
  fi

  new=$(next_patch "$live")
  tmp="$pbx.versionbump.$$"
  if awk -v v="$new" '{ gsub(/MARKETING_VERSION = "?[^";]*"?;/, "MARKETING_VERSION = " v ";"); print }' "$pbx" > "$tmp" && cat "$tmp" > "$pbx"; then
    rm -f "$tmp"
    log "live version is $live and the project said $current, so this build is $new (not committed)"
  else
    rm -f "$tmp"
    log "couldn't write the new version, building $current"
  fi
  return 0
}

main "$@" || true
exit 0
