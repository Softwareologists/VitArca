#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
fixture=$(mktemp -d)
server_pid=
cleanup() {
  [[ -n "$server_pid" ]] && kill "$server_pid" 2>/dev/null || true
  rm -rf "$fixture"
}
trap cleanup EXIT
cd "$fixture"
printf 'version: 1.5.0+9\n' > pubspec.yaml
mkdir -p fastlane/metadata/android/en-US/changelogs
printf 'Trends now group tests by panel.\n' > fastlane/metadata/android/en-US/changelogs/9.txt
printf 'bundle' > app.aab

cat > fake_play.py <<'EOF'
import http.server, json, sys

log_path, port_path, fail_track = sys.argv[1], sys.argv[2], sys.argv[3] == "fail-track"

class Handler(http.server.BaseHTTPRequestHandler):
    def handle_one(self, method):
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length).decode("utf-8", "replace") if length else ""
        with open(log_path, "a") as log:
            log.write(json.dumps({"method": method, "path": self.path, "body": body,
                                  "auth": self.headers.get("Authorization")}) + "\n")
        status, reply = 200, {}
        if method == "POST" and self.path.endswith("/edits"):
            reply = {"id": "edit-1"}
        elif method == "POST" and "/bundles" in self.path:
            reply = {"versionCode": 9}
        elif method == "PUT" and fail_track:
            status, reply = 403, {"error": {"message": "The caller does not have permission"}}
        elif method == "DELETE":
            status = 204
        self.send_response(status)
        if status == 204:
            self.end_headers()
            return
        payload = json.dumps(reply).encode()
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_POST(self): self.handle_one("POST")
    def do_PUT(self): self.handle_one("PUT")
    def do_DELETE(self): self.handle_one("DELETE")
    def log_message(self, *args): pass

server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(port_path, "w") as port_file:
    port_file.write(str(server.server_port))
server.serve_forever()
EOF

start_fake() {
  rm -f requests.log port
  python3 -I fake_play.py requests.log port "$1" &
  server_pid=$!
  for _ in $(seq 50); do [[ -s port ]] && return; sleep 0.1; done
  echo 'Fake Play API did not start.' >&2
  exit 1
}

stop_fake() {
  kill "$server_pid"
  wait "$server_pid" 2>/dev/null || true
  server_pid=
}

upload() {
  PLAY_ACCESS_TOKEN=test-token PLAY_API_ROOT="http://127.0.0.1:$(cat port)" \
    PLAY_TRACK=alpha PLAY_RELEASE_STATUS=draft \
    bash "$here/play-upload.sh" app.aab v1.5.0
}

start_fake ok
upload >/dev/null
stop_fake
python3 -I - requests.log <<'EOF'
import json, sys
requests = [json.loads(line) for line in open(sys.argv[1])]
steps = [(r["method"], r["path"].split("?")[0].rsplit("/tech.softwareologists.vitarca", 1)[1]) for r in requests]
assert steps == [
    ("POST", "/edits"),
    ("POST", "/edits/edit-1/bundles"),
    ("PUT", "/edits/edit-1/tracks/alpha"),
    ("POST", "/edits/edit-1:commit"),
], steps
assert all(r["auth"] == "Bearer test-token" for r in requests)
track = json.loads(requests[2]["body"])
assert track == {"track": "alpha", "releases": [{
    "name": "1.5.0", "versionCodes": ["9"], "status": "draft",
    "releaseNotes": [{"language": "en-US", "text": "Trends now group tests by panel."}],
}]}, track
EOF

start_fake fail-track
if upload >/dev/null 2>&1; then
  echo 'Upload succeeded although the track update failed.' >&2
  exit 1
fi
stop_fake
python3 -I - requests.log <<'EOF'
import json, sys
requests = [json.loads(line) for line in open(sys.argv[1])]
methods = [(r["method"], r["path"].rsplit("/", 1)[1]) for r in requests]
assert ("DELETE", "edit-1") in methods, methods
assert not any(path.endswith(":commit") for _, path in methods), methods
EOF
echo 'Play upload checks passed.'
