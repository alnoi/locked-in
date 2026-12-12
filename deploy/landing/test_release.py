import importlib.util
import io
import json
import hashlib
import tarfile
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('release', Path(__file__).with_name('verify-release.py'))
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class ReleaseValidationTests(unittest.TestCase):
    def fixture(self, path, tag='v0.1.0', commit='a' * 40, build=10001):
        downloads = path / 'dist/downloads'
        downloads.mkdir(parents=True)
        content = b'isolated test artifact'
        checksum = hashlib.sha256(content).hexdigest()
        (downloads / 'TrackIt-macOS.dmg').write_bytes(content)
        (downloads / 'TrackIt-macOS.dmg.sha256').write_text(f'{checksum}  TrackIt-macOS.dmg\n')
        value = dict(tag=tag, version=tag[1:], commit=commit, build=build, sha256=checksum, size=len(content), file='TrackIt-macOS.dmg', architectures=['arm64', 'x86_64'], notarized=False)
        (downloads / 'release.json').write_text(json.dumps(value))
        return value

    def test_correct_release_and_identical_retry(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'new'
            value = self.fixture(path)
            self.assertEqual(release.verify(path, 'v0.1.0', 'a' * 40, path), value)

    def test_corrupted_download_is_rejected(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root)
            self.fixture(path)
            (path / 'dist/downloads/TrackIt-macOS.dmg').write_bytes(b'changed')
            with self.assertRaisesRegex(ValueError, 'checksum'):
                release.verify(path, 'v0.1.0', 'a' * 40)

    def test_older_version_cannot_replace_newer(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            self.fixture(root / 'old', tag='v0.2.0')
            self.fixture(root / 'new')
            with self.assertRaisesRegex(ValueError, 'newer'):
                release.verify(root / 'new', 'v0.1.0', 'a' * 40, root / 'old')

    def test_version_cannot_be_reused_for_another_commit(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            self.fixture(root / 'old')
            self.fixture(root / 'new', commit='b' * 40)
            with self.assertRaisesRegex(ValueError, 'reused'):
                release.verify(root / 'new', 'v0.1.0', 'b' * 40, root / 'old')

    def test_archive_cannot_escape_directory_or_create_links(self):
        for name, kind in [('../escaped', tarfile.REGTYPE), ('dist/escape', tarfile.SYMTYPE)]:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as root:
                root = Path(root)
                with tarfile.open(root / 'payload.tar.gz', 'w:gz') as archive:
                    item = tarfile.TarInfo(name)
                    item.type = kind
                    item.linkname = '/tmp/escape'
                    archive.addfile(item, io.BytesIO())
                with self.assertRaises(ValueError):
                    release.unpack(root / 'payload.tar.gz', root / 'output')
                self.assertFalse((root / 'escaped').exists())


if __name__ == '__main__':
    unittest.main()
