#!/usr/bin/env bash
set -euo pipefail

version=$(sed -nE 's/^version:[[:space:]]*([^[:space:]]+)[[:space:]]*$/\1/p' pubspec.yaml)
if [[ ! "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?)\+([1-9][0-9]*)$ ]]; then
  echo 'pubspec.yaml must contain a semantic version with a positive Android build number.' >&2
  exit 1
fi
expected_tag="v${BASH_REMATCH[1]}"
if [[ "${1:-}" != "$expected_tag" ]]; then
  echo "Release tag must be $expected_tag to match pubspec.yaml (got ${1:-<empty>})." >&2
  exit 1
fi
printf 'Validated %s (Android version code %s)\n' "$expected_tag" "${BASH_REMATCH[3]}"
