#!/usr/bin/env bash
# Uploads a signed app bundle to a Google Play track as one Play Developer API edit.
# Usage: play-upload.sh <bundle.aab> <release tag>
set -euo pipefail

bundle=${1:?Usage: play-upload.sh <bundle.aab> <release tag>}
tag=${2:?Usage: play-upload.sh <bundle.aab> <release tag>}
: "${PLAY_ACCESS_TOKEN:?Missing PLAY_ACCESS_TOKEN}"
package=${PLAY_PACKAGE_NAME:-tech.softwareologists.vitarca}
track=${PLAY_TRACK:-alpha}
status=${PLAY_RELEASE_STATUS:-draft}
api=${PLAY_API_ROOT:-https://androidpublisher.googleapis.com}
edits="$api/androidpublisher/v3/applications/$package/edits"

notes=$(bash "$(dirname "$0")/validate-release-notes.sh")
version_code=$(basename "$notes" .txt)

call() {
  local method=$1 url=$2 body
  shift 2
  if ! body=$(curl --silent --show-error --fail-with-body --max-time 900 \
    -X "$method" -H "Authorization: Bearer $PLAY_ACCESS_TOKEN" "$@" "$url"); then
    printf '%s %s failed: %s\n' "$method" "${url%%\?*}" "$body" >&2
    return 1
  fi
  printf '%s' "$body"
}

edit_id=$(call POST "$edits" -H 'Content-Type: application/json' --data '{}' | jq -er .id)
committed=false
discard_edit() {
  if [[ "$committed" != true ]]; then
    call DELETE "$edits/$edit_id" >/dev/null || true
  fi
}
trap discard_edit EXIT

uploaded=$(call POST "$api/upload/androidpublisher/v3/applications/$package/edits/$edit_id/bundles?uploadType=media" \
  -H 'Content-Type: application/octet-stream' --data-binary "@$bundle" | jq -er .versionCode)
if [[ "$uploaded" != "$version_code" ]]; then
  echo "Bundle has version code $uploaded, but pubspec.yaml says $version_code." >&2
  exit 1
fi

jq -n --arg track "$track" --arg name "${tag#v}" --arg code "$version_code" --arg status "$status" \
  --rawfile text "$notes" \
  '{track: $track, releases: [{name: $name, versionCodes: [$code], status: $status,
    releaseNotes: [{language: "en-US", text: ($text | sub("\\s+$"; ""))}]}]}' |
  call PUT "$edits/$edit_id/tracks/$track" -H 'Content-Type: application/json' --data-binary @- >/dev/null
call POST "$edits/$edit_id:commit" >/dev/null
committed=true
echo "Uploaded version code $version_code to the $track track as $status."
