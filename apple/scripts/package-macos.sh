#!/bin/bash
set -Eeuo pipefail

# Package an already signed app. Never alters an installed copy or user data.
if [[ $# -lt 2 ]]; then
  echo 'Usage: package-macos.sh /path/to/TrackIt.app /path/to/TrackIt-macOS.dmg' >&2
  exit 2
fi
app_bundle=$1
output_file=$2
if [[ ! -d "$app_bundle/Contents" || "$output_file" != *.dmg ]]; then
  echo 'Expected an application bundle and a .dmg output path.' >&2
  exit 2
fi
codesign --verify --deep --strict "$app_bundle"
mkdir -p "$(dirname "$output_file")"
package_stage=$(mktemp -d "${TMPDIR:-/tmp}/trackit-dmg.XXXXXX")
package_mount=""
package_output=""
cleanup() {
  if [[ -n "$package_mount" ]]; then
    if ! hdiutil detach "$package_mount" >/dev/null 2>&1; then
      echo "Could not detach verification volume; preserved $package_stage" >&2
      return
    fi
  fi
  rm -rf "$package_stage"
  if [[ -n "$package_output" ]]; then rm -f "$package_output"; fi
}
trap cleanup EXIT
mkdir "$package_stage/payload"
ditto "$app_bundle" "$package_stage/payload/TrackIt.app"
ln -s /Applications "$package_stage/payload/Applications"
scripts_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
command -v uvx >/dev/null || { echo 'Install uv to build the styled DMG.' >&2; exit 2; }
xcrun swift "$scripts_dir/dmg-background.swift" "$package_stage/artwork"
python3 - "$app_bundle" "$package_stage/payload/.trackit-installer.json" <<'MANIFEST'
import hashlib
import json
import plistlib
import sys
from pathlib import Path
app = Path(sys.argv[1])
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
if info.get("CFBundleIdentifier") != "com.alan.planner":
    raise SystemExit("Expected a TrackIt application bundle")
def checksum(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()
manifest = {
    "bundleID": info["CFBundleIdentifier"],
    "executableSHA256": checksum(app / "Contents/MacOS" / info["CFBundleExecutable"]),
    "codeSealSHA256": checksum(app / "Contents/_CodeSignature/CodeResources"),
}
Path(sys.argv[2]).write_text(json.dumps(manifest), encoding="utf-8")
MANIFEST
uvx --from 'dmgbuild==1.6.7' dmgbuild \
  -s "$scripts_dir/dmg-settings.py" \
  -D "app=$package_stage/payload/TrackIt.app" \
  -D "marker=$package_stage/payload/.trackit-installer.json" \
  -D "background=$package_stage/artwork/background.png" \
  TrackIt "$package_stage/TrackIt.dmg"
hdiutil verify "$package_stage/TrackIt.dmg"
mkdir "$package_stage/verify"
package_mount="$package_stage/verify"
hdiutil attach -readonly -nobrowse -mountpoint "$package_mount" "$package_stage/TrackIt.dmg" >/dev/null
codesign --verify --deep --strict "$package_mount/TrackIt.app"
hdiutil detach "$package_mount" >/dev/null
package_mount=""
# Copy to a temporary sibling first, so an HTTP request never gets a partial image.
package_output=$(mktemp "${output_file}.XXXXXX")
cp "$package_stage/TrackIt.dmg" "$package_output"
chmod 644 "$package_output"
mv -f "$package_output" "$output_file"
shasum -a 256 "$output_file"
