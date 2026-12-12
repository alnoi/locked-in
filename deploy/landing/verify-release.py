#!/usr/bin/env python3
"""Validate the immutable release before it replaces the currently served landing."""
import hashlib
import json
import re
import shutil
import sys
import tarfile
from pathlib import Path


def manifest(directory):
    directory = Path(directory)
    value = json.loads((directory / 'dist/downloads/release.json').read_text())
    if not re.fullmatch(r'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)', value['tag']):
        raise ValueError('Invalid release tag')
    if value['version'] != value['tag'][1:] or not re.fullmatch(r'[0-9a-f]{40}', value['commit']):
        raise ValueError('Invalid version or commit')
    if type(value['build']) is not int or value['build'] < 1:
        raise ValueError('Invalid build number')
    if value['file'] != 'TrackIt-macOS.dmg' or value['architectures'] != ['arm64', 'x86_64'] or value['notarized'] is not False:
        raise ValueError('Unexpected artifact type')
    dmg = directory / 'dist/downloads' / value['file']
    digest = hashlib.sha256()
    with dmg.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    checksum = digest.hexdigest()
    if not re.fullmatch(r'[0-9a-f]{64}', value['sha256']) or checksum != value['sha256'] or dmg.stat().st_size != value['size']:
        raise ValueError('DMG checksum or size mismatch')
    expected = f'{checksum}  {dmg.name}\n'
    if (dmg.with_name(dmg.name + '.sha256')).read_text() != expected:
        raise ValueError('Checksum file mismatch')
    return value


def verify(directory, tag, commit, previous=None):
    value = manifest(directory)
    if value['tag'] != tag or value['commit'] != commit:
        raise ValueError('Artifact does not match the requested tag/commit')
    if previous and (Path(previous) / 'dist/downloads/release.json').is_file():
        old = manifest(previous)
        version = lambda data: tuple(map(int, data['version'].split('.')))
        if version(value) < version(old):
            raise ValueError('Refusing to replace a newer release')
        if version(value) == version(old) and (value['commit'] != old['commit'] or value['build'] < old['build']):
            raise ValueError('A version cannot be reused for a different commit or older build')
    return value


def site_manifest(directory, expected_commit=None):
    directory = Path(directory)
    value = json.loads((directory / 'dist/site-release.json').read_text())
    if not re.fullmatch(r'[0-9a-f]{40}', value['commit']):
        raise ValueError('Invalid landing commit')
    if expected_commit and value['commit'] != expected_commit:
        raise ValueError('Landing does not match the requested commit')
    for name in ['server.mjs', 'copy.mjs', 'dist/index.html', 'dist/styles.css', 'dist/app.js', 'dist/copy.mjs']:
        if not (directory / name).is_file():
            raise ValueError('Incomplete landing payload')
    return value


def stage_site(directory, commit, previous):
    directory, previous = Path(directory), Path(previous)
    site_manifest(directory, commit)
    downloads = directory / 'dist/downloads'
    if downloads.exists():
        raise ValueError('A site deployment must not supply app downloads')
    old = manifest(previous)
    shutil.copytree(previous / 'dist/downloads', downloads)
    if manifest(directory) != old:
        raise ValueError('Site deployment changed the app release')


def stage_app(directory, tag, commit, previous):
    directory, previous = Path(directory), Path(previous)
    verify(directory, tag, commit, previous)
    # Only the download changes on an app release. Preserve the active website,
    # which may have received newer content while the Mac build was running.
    for name in ['server.mjs', 'copy.mjs']:
        shutil.copy2(previous / name, directory / name)
    for item in (directory / 'dist').iterdir():
        if item.name != 'downloads':
            if item.is_dir():
                shutil.rmtree(item)
            else:
                item.unlink()
    for item in (previous / 'dist').iterdir():
        if item.name != 'downloads':
            target = directory / 'dist' / item.name
            if item.is_dir():
                shutil.copytree(item, target)
            else:
                shutil.copy2(item, target)
    manifest(directory)


def unpack(archive, target):
    target = Path(target)
    target.mkdir(mode=0o755)
    with tarfile.open(archive, 'r:gz') as source:
        members = source.getmembers()
        if len(members) > 2000 or sum(item.size for item in members) > 1024**3:
            raise ValueError('Archive is too large')
        for item in members:
            path = Path(item.name)
            if path.is_absolute() or '..' in path.parts or not path.parts:
                raise ValueError('Invalid archive path')
            if path.parts[0] not in ('server.mjs', 'copy.mjs', 'dist') or not (item.isfile() or item.isdir()):
                raise ValueError('Archive contains unexpected files or links')
        for item in members:
            path = target / item.name
            if item.isdir():
                path.mkdir(parents=True, exist_ok=True)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                with source.extractfile(item) as src, path.open('xb') as dest:
                    while chunk := src.read(1024 * 1024):
                        dest.write(chunk)
                path.chmod(0o644)


if __name__ == '__main__':
    command, *args = sys.argv[1:]
    if command == 'unpack':
        unpack(*args)
    elif command == 'stage-site':
        stage_site(*args)
    elif command == 'stage-app':
        stage_app(*args)
    elif command == 'verify-site':
        print(json.dumps(site_manifest(*args)))
    elif command == 'verify':
        value = verify(*args)
        print(f"Verified {value['tag']} ({value['commit']})")
    else:
        raise SystemExit('Expected unpack, verify, verify-site, stage-site or stage-app')
