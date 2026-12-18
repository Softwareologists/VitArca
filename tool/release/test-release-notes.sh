#!/usr/bin/env bash
set -euo pipefail

validator="$(cd "$(dirname "$0")" && pwd)/validate-release-notes.sh"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
printf 'version: 1.5.0+9\n' > pubspec.yaml
notes=fastlane/metadata/android/en-US/changelogs/9.txt
mkdir -p "$(dirname "$notes")"

accept() {
  if [[ "$(bash "$validator")" != "$notes" ]]; then
    echo "Expected $notes to be accepted: $1" >&2
    exit 1
  fi
}

reject() {
  if bash "$validator" >/dev/null 2>&1; then
    echo "Unexpectedly accepted release notes: $1" >&2
    exit 1
  fi
}

reject 'missing file'
: > "$notes"
reject 'empty file'
printf '%0.sa' $(seq 501) > "$notes"
reject '501 characters'
printf '%0.s•' $(seq 500) > "$notes"
printf '\n' >> "$notes"
accept '500 multi-byte characters and a trailing newline'
echo 'Release notes checks passed.'
