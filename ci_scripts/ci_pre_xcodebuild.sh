#!/bin/sh
# Xcode Cloud runs this before each build. If Apple has already approved the version in the
# project, it raises the version for this build so the upload isn't refused (see
# next_version.py). It never fails the build.
#
# Xcode Cloud only runs this when it sits in a folder named ci_scripts next to the
# .xcodeproj or .xcworkspace that the workflow uses.

script_dir=$(cd "$(dirname "$0")" && pwd)
project=$(find "$(dirname "$script_dir")" -maxdepth 2 -name project.pbxproj -path '*.xcodeproj/*' | head -n 1)

if [ -z "$project" ]; then
  echo "next_version: no Xcode project next to ci_scripts; keeping the version"
elif command -v python3 >/dev/null 2>&1; then
  python3 "$script_dir/next_version.py" "$project" || true
else
  echo "next_version: python3 not found; keeping the version"
fi
exit 0
