#!/usr/bin/env bash
# Regenerates tool/fdroid/pubspec.lock from pubspec.yaml and pubspec.lock
# without ML Kit. With --check, fails when the committed lockfile is stale.
#
# Usage: tool/fdroid/update-lock.sh [--check]
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
flutter_bin=${FLUTTER_BIN:-flutter}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/tool/fdroid" "$work/lib"
cp "$repo_root/pubspec.yaml" "$repo_root/pubspec.lock" "$work/"
cp -R "$repo_root/tool/fdroid/." "$work/tool/fdroid/"
(
  cd "$work"
  tool/fdroid/strip-ocr.sh --keep-lock
  "$flutter_bin" pub get >/dev/null
)

if [[ "${1:-}" == "--check" ]]; then
  if ! diff -u "$repo_root/tool/fdroid/pubspec.lock" "$work/pubspec.lock"; then
    echo 'tool/fdroid/pubspec.lock is stale. Run tool/fdroid/update-lock.sh.' >&2
    exit 1
  fi
  echo 'tool/fdroid/pubspec.lock is current.'
else
  cp "$work/pubspec.lock" "$repo_root/tool/fdroid/pubspec.lock"
  echo 'Updated tool/fdroid/pubspec.lock.'
fi
