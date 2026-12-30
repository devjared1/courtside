#!/bin/bash
# Pulls the screenshots out of a test result and names them as the test did.
#
#   ci/export-screenshots.sh <result.xcresult> <output folder>
set -euo pipefail

raw="$(mktemp -d)"
xcrun xcresulttool export attachments --path "$1" --output-path "$raw"
mkdir -p "$2"
python3 - "$raw" "$2" <<'PY'
import json, pathlib, re, shutil, sys
raw, out = map(pathlib.Path, sys.argv[1:])
for test in json.loads((raw / "manifest.json").read_text()):
    for item in test["attachments"]:
        # "03-live_0_<uuid>.png" becomes "03-live.png". Anything else is Xcode's own.
        name = re.match(r"(\d\d-[a-z-]+)", item["suggestedHumanReadableName"])
        if name:
            shutil.copy(raw / item["exportedFileName"], out / (name.group(1) + ".png"))
PY
# The simulator takes these in the screen's own portrait orientation. Turn them the right way up.
for image in "$2"/*-landscape.png; do
  [ -e "$image" ] && sips --rotate 270 "$image" > /dev/null
done
ls "$2"
