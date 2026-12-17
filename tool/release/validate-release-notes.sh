#!/usr/bin/env bash
set -euo pipefail

version=$(sed -nE 's/^version:[[:space:]]*([^[:space:]]+)[[:space:]]*$/\1/p' pubspec.yaml)
if [[ ! "$version" =~ \+([1-9][0-9]*)$ ]]; then
  echo 'pubspec.yaml must contain a version with a positive Android build number.' >&2
  exit 1
fi
version_code=${BASH_REMATCH[1]}
notes="fastlane/metadata/android/en-US/changelogs/$version_code.txt"
if [[ ! -s "$notes" ]]; then
  echo "Write the release notes for Android version code $version_code in $notes." >&2
  exit 1
fi
length=$(printf '%s' "$(cat "$notes")" | LC_ALL=C.UTF-8 wc -m)
if ((length > 500)); then
  echo "$notes has $length characters; Google Play allows 500." >&2
  exit 1
fi
printf '%s\n' "$notes"
