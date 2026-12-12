#!/usr/bin/env bash
set -Eeuo pipefail
[[ $# == 2 ]] || { echo 'Usage: deploy.sh vX.Y.Z COMMIT' >&2; exit 2; }
tag=$1
commit=$2
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ && "$commit" =~ ^[0-9a-f]{40}$ ]] || exit 2
incoming=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root="${TRACKIT_LANDING_ROOT:-$HOME/trackit/landing}"
[[ -f "$root/.env" && -f "$root/compose.yaml" ]] || { echo 'Existing landing configuration is required' >&2; exit 1; }
exec 9>"$root/deploy.lock"
flock -w 120 9
cd "$incoming"
sha256sum --check landing.tar.gz.sha256
mkdir -p "$root/releases"
release=$(mktemp -d "$root/releases/${tag}-${commit:0:12}.XXXXXX")
# mktemp reserves the name; unpack creates the directory itself.
rmdir "$release"
python3 verify-release.py unpack landing.tar.gz "$release"
previous=$(python3 - "$root/.env" <<'PY'
import sys
from pathlib import Path
for line in Path(sys.argv[1]).read_text().splitlines():
    if line.startswith('LANDING_RELEASE_DIR='):
        print(line.split('=', 1)[1].strip().strip('"\''))
        break
else:
    raise SystemExit('Missing LANDING_RELEASE_DIR')
PY
)
[[ -d "$previous" ]] || { echo 'Previous landing release is missing' >&2; exit 1; }
python3 verify-release.py verify "$release" "$tag" "$commit" "$previous"
cp compose.yaml "$release/compose.yaml"
backup=$(mktemp "$root/.env.backup.XXXXXX")
cp -p "$root/.env" "$backup"
rollback() {
  failure=$?
  trap - EXIT HUP INT TERM
  if [[ $failure != 0 ]]; then
    echo 'Release failed; restoring previous landing' >&2
    cp -p "$backup" "$root/.env"
    docker compose --env-file "$root/.env" -f "$root/compose.yaml" up -d --wait --wait-timeout 90 || true
  fi
  rm -f "$backup"
  exit "$failure"
}
trap rollback EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
python3 - "$root/.env" "$release" <<'PY'
import os, sys
from pathlib import Path
file, release = Path(sys.argv[1]), sys.argv[2]
lines = file.read_text().splitlines()
lines = ['LANDING_RELEASE_DIR=' + release if line.startswith('LANDING_RELEASE_DIR=') else line for line in lines]
temp = file.with_name('.env.next')
temp.write_text('\n'.join(lines) + '\n')
temp.chmod(0o600)
os.replace(temp, file)
PY
docker compose --env-file "$root/.env" -f "$release/compose.yaml" up -d --wait --wait-timeout 90
# Check the actual public download through HTTPS before declaring the release successful.
curl --fail --silent --show-error --retry 3 --max-time 30 'https://trackit.day/downloads/release.json' -o "$incoming/public-release.json"
python3 - "$incoming/public-release.json" "$release/dist/downloads/release.json" <<'PY'
import json, sys
from pathlib import Path
if json.loads(Path(sys.argv[1]).read_text()) != json.loads(Path(sys.argv[2]).read_text()):
    raise SystemExit('Public release metadata does not match')
PY
expected=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sha256"])' "$incoming/public-release.json")
actual=$(curl --fail --silent --show-error --max-time 180 'https://trackit.day/downloads/TrackIt-macOS.dmg' | sha256sum | cut -d ' ' -f 1)
[[ "$actual" == "$expected" ]] || { echo 'Public DMG checksum mismatch' >&2; exit 1; }
cp "$release/compose.yaml" "$root/compose.yaml.next"
mv "$root/compose.yaml.next" "$root/compose.yaml"
printf '%s %s\n' "$tag" "$commit" > "$root/current.release.next"
mv "$root/current.release.next" "$root/current.release"
printf 'Deployed %s (%s)\n' "$tag" "$commit"
