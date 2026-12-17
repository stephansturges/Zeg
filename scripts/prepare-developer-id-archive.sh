#!/usr/bin/env bash
# Package the existing SwiftPM bundle for Xcode's cloud-managed Developer ID.
# This step is local. The caller chooses when to submit the archive to Apple.
set -euo pipefail

if [[ $# -ne 2 || "$1" != */Zeg.app || "$2" != *.xcarchive ]]; then
  echo 'Usage: scripts/prepare-developer-id-archive.sh PATH/Zeg.app NEW.xcarchive' >&2
  exit 2
fi
: "${APPLE_DEVELOPMENT_IDENTITY:?select your Apple Development signing identity}"
: "${APPLE_TEAM_ID:?select your Apple Developer team}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
archive="$2"
app="$archive/Products/Applications/Zeg.app"
[[ ! -e "$archive" && ! -e "$archive.export.plist" ]] || {
  echo 'Choose a new archive path.' >&2
  exit 1
}
codesign --verify --deep --strict "$1"
[[ "$(plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist")" == com.stephansturges.zeg ]]
mkdir -p "$archive/Products/Applications"
ditto --norsrc "$1" "$app"
codesign --force --options runtime --timestamp=none --sign "$APPLE_DEVELOPMENT_IDENTITY" \
  --entitlements "$root/Documentation/Distribution/Zeg.entitlements" "$app"
codesign --verify --deep --strict "$app"

python3 - "$archive" "$app" "$APPLE_TEAM_ID" <<'PY'
from datetime import datetime, timezone
from pathlib import Path
import plistlib
import subprocess
import sys

archive, app = map(Path, sys.argv[1:3])
team = sys.argv[3]
details = subprocess.check_output(
    ["codesign", "-dvvv", app], stderr=subprocess.STDOUT, text=True
).splitlines()
identity = next((line.split("=", 1)[1] for line in details if line.startswith("Authority=Apple Development: ")), None)
if not identity or f"TeamIdentifier={team}" not in details:
    raise SystemExit("Expected an Apple Development identity for the chosen team")
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
meta = {
    "ArchiveVersion": 2,
    "CreationDate": datetime.now(timezone.utc).replace(tzinfo=None),
    "Name": "Zeg",
    "SchemeName": "Zeg",
    "ApplicationProperties": {
        "ApplicationPath": "Applications/Zeg.app",
        "Architectures": ["arm64"],
        "SigningIdentity": identity,
        "Team": team,
        **{k: info[k] for k in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion")},
    },
}
(archive / "Info.plist").write_bytes(plistlib.dumps(meta))
options = {
    "method": "developer-id",
    "destination": "upload",
    "teamID": team,
    "signingStyle": "automatic",
    "uploadSymbols": False,
    "stripSwiftSymbols": False,
}
Path(str(archive) + ".export.plist").write_bytes(plistlib.dumps(options))
PY
printf 'Prepared %s for Developer ID distribution through Xcode.\n' "$archive"
