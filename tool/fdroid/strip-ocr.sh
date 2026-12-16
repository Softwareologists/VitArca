#!/usr/bin/env bash
# Removes ML Kit from a checkout: drops the dependency, installs the F-Droid
# lockfile and swaps in the OCR overlay. Run from the repository root.
#
# Usage: tool/fdroid/strip-ocr.sh [--keep-lock]
#   --keep-lock  leaves pubspec.lock alone (used by update-lock.sh).
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_root"

mlkit_line='  google_mlkit_text_recognition: ^1.0.3'
if ! grep -qxF "$mlkit_line" pubspec.yaml; then
  echo "strip-ocr: expected '$mlkit_line' in pubspec.yaml; update tool/fdroid/strip-ocr.sh." >&2
  exit 1
fi
grep -vxF "$mlkit_line" pubspec.yaml > pubspec.yaml.tmp
mv pubspec.yaml.tmp pubspec.yaml

if [[ "${1:-}" != "--keep-lock" ]]; then
  cp tool/fdroid/pubspec.lock pubspec.lock
fi

cp -R tool/fdroid/overlay/. .
rm -f lib/features/parsing/data/mlkit_ocr_engine.dart
rm -f assets/licenses/mlkit.json.gz

if grep -rq 'google_mlkit' lib; then
  echo 'strip-ocr: lib/ still references google_mlkit.' >&2
  exit 1
fi
