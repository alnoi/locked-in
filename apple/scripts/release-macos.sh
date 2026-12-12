#!/bin/bash
# Build a universal release without touching the installed application or its data.
set -Eeuo pipefail
[[ $# == 3 ]] || { echo 'Usage: release-macos.sh vX.Y.Z BUILD_NUMBER OUTPUT_DIRECTORY' >&2; exit 2; }
tag=$1
build=$2
[[ "$tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ && "$build" =~ ^[1-9][0-9]*$ ]] || exit 2
: "${MACOS_SIGNING_IDENTITY:?Set the SHA-1 fingerprint of the signing certificate}"
[[ "$MACOS_SIGNING_IDENTITY" =~ ^[A-Fa-f0-9]{40}$ ]] || exit 2
scripts_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$scripts_dir/../.." && pwd)
output=$(mkdir -p "$3" && cd "$3" && pwd)
[[ ! -e "$output/TrackIt-macOS.dmg" ]] || { echo 'Output already contains a release' >&2; exit 2; }
stage=$(mktemp -d "${TMPDIR:-/tmp}/trackit-release.XXXXXX")
trap 'rm -rf "$stage"' EXIT
version=${tag#v}
commit=$(git -C "$repo" rev-parse HEAD)
[[ "$(git -C "$repo" rev-list -n 1 "$tag")" == "$commit" ]] || { echo 'Checkout does not match release tag' >&2; exit 1; }
xcodebuild -project "$repo/apple/Planner.xcodeproj" -scheme Planner -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$stage/DerivedData" \
  'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
  ENABLE_DEBUG_DYLIB=NO DEVELOPMENT_TEAM=8PXFA2R38Q \
  "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build" build
app="$stage/DerivedData/Build/Products/Release/TrackIt.app"
# Retain the existing non-sandboxed main app and sandboxed widget entitlements.
python3 - "$repo/apple" "$stage" <<'PY'
import plistlib, sys
from pathlib import Path
root, stage = map(Path, sys.argv[1:])
for source, name in [('Planner/Planner.macOS.entitlements', 'app'), ('LockedInWidgets/LockedInWidgets.macOS.entitlements', 'widgets')]:
    value = plistlib.loads((root / source).read_bytes().replace(b'$(DEVELOPMENT_TEAM)', b'8PXFA2R38Q'))
    (stage / (name + '.entitlements')).write_bytes(plistlib.dumps(value))
PY
sign=(codesign --force --sign "$MACOS_SIGNING_IDENTITY" --options 0)
if [[ -n "${MACOS_KEYCHAIN:-}" ]]; then sign+=(--keychain "$MACOS_KEYCHAIN"); fi
while IFS= read -r -d '' library; do "${sign[@]}" "$library"; done < <(find "$app" -type f -name '*.dylib' -print0)
"${sign[@]}" --entitlements "$stage/widgets.entitlements" "$app/Contents/PlugIns/LockedInWidgets.appex"
"${sign[@]}" --entitlements "$stage/app.entitlements" "$app"
codesign --verify --deep --strict "$app"
for binary in "$app/Contents/MacOS/TrackIt" "$app/Contents/PlugIns/LockedInWidgets.appex/Contents/MacOS/LockedInWidgets"; do
  for architecture in arm64 x86_64; do
    lipo "$binary" -verify_arch "$architecture"
  done
done
"$scripts_dir/package-macos.sh" "$app" "$output/TrackIt-macOS.dmg"
python3 - "$output" "$tag" "$build" "$commit" "$app" <<'PY'
import hashlib, json, plistlib, sys
from pathlib import Path
output, tag, build, commit, app = sys.argv[1:]
output, app = Path(output), Path(app)
for bundle in [app, app / 'Contents/PlugIns/LockedInWidgets.appex']:
    info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
    if info['CFBundleShortVersionString'] != tag[1:] or info['CFBundleVersion'] != build:
        raise SystemExit('Application and widget versions must match the release')
dmg = output / 'TrackIt-macOS.dmg'
with dmg.open('rb') as stream:
    checksum = hashlib.file_digest(stream, 'sha256').hexdigest()
manifest = dict(tag=tag, version=tag[1:], build=int(build), commit=commit, sha256=checksum,
                size=dmg.stat().st_size, file=dmg.name, architectures=['arm64', 'x86_64'], notarized=False)
(output / 'release.json').write_text(json.dumps(manifest, indent=2) + '\n')
(output / 'TrackIt-macOS.dmg.sha256').write_text(f'{checksum}  {dmg.name}\n')
PY
