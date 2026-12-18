#!/usr/bin/env bash
# Assembles the landing site into the folder named by the first argument: the
# pages in site/, the store screenshots and icon, and privacy.html with
# PRIVACY.md rendered into it by the GitHub Markdown API. Needs an
# authenticated gh. The Pages workflow and local previews both run this script.
set -euo pipefail

out=${1:?usage: tool/site/build.sh <output-folder>}
root=$(cd "$(dirname "$0")/../.." && pwd)
images="$root/fastlane/metadata/android/en-US/images"

mkdir -p "$out/img"
cp -r "$root/site/." "$out/"
cp "$images"/phoneScreenshots/*.png "$images/icon.png" "$images/featureGraphic.png" "$out/img/"

policy=$(mktemp)
trap 'rm -f "$policy"' EXIT
gh api markdown -f mode=gfm -F text=@"$root/PRIVACY.md" > "$policy"

python3 - "$out/privacy.html" "$policy" <<'PY'
import pathlib
import re
import sys


def label_cells(table):
    heads = [re.sub(r"<[^>]+>", "", h).strip() for h in re.findall(r"<th[^>]*>(.*?)</th>", table, re.S)]

    def label_row(row):
        cells = iter(heads)
        return re.sub(r"<td>", lambda _: f'<td data-label="{next(cells, "")}">', row.group(0))

    return re.sub(r"<tr>.*?</tr>", label_row, table, flags=re.S)


page = pathlib.Path(sys.argv[1])
marker = "<!-- policy -->"
html = page.read_text()
if html.count(marker) != 1:
    sys.exit(f"{page} must contain {marker} exactly once")
policy = re.sub(r"<table.*?</table>", lambda t: label_cells(t.group(0)), pathlib.Path(sys.argv[2]).read_text(), flags=re.S)
page.write_text(html.replace(marker, policy))
PY
