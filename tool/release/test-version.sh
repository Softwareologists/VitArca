#!/usr/bin/env bash
set -euo pipefail

validator="$(cd "$(dirname "$0")" && pwd)/validate-version.sh"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"

accept() {
  printf 'version: %s\n' "$1" > pubspec.yaml
  bash "$validator" "$2"
}

reject() {
  printf 'version: %s\n' "$1" > pubspec.yaml
  if bash "$validator" "$2" >/dev/null 2>&1; then
    echo "Unexpectedly accepted version $1 with tag $2" >&2
    exit 1
  fi
}

accept '1.0.0+1' 'v1.0.0'
accept '1.2.0-rc.1+12' 'v1.2.0-rc.1'
reject '1.0.0+1' 'v1.0.1'
reject '1.0.0+1' '1.0.0'
reject '1.0.0+1' ''
reject '1.0.0' 'v1.0.0'
reject '1.0.0+0' 'v1.0.0'
reject 'not-a-version+1' 'vnot-a-version'
echo 'Release version checks passed.'
