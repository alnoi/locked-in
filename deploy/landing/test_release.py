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

    def site_fixture(self, path, commit):
        path.mkdir(parents=True, exist_ok=True)
        (path / 'dist').mkdir(exist_ok=True)
        for name in ['server.mjs', 'copy.mjs', 'dist/index.html', 'dist/styles.css', 'dist/app.js', 'dist/copy.mjs']:
            (path / name).write_text('website ' + commit)
        (path / 'dist/site-release.json').write_text(json.dumps({'commit': commit}))

    def test_site_update_keeps_the_exact_active_app(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            old = self.fixture(root / 'previous')
            self.site_fixture(root / 'previous', 'a' * 40)
            self.site_fixture(root / 'site', 'b' * 40)
            release.stage_site(root / 'site', 'b' * 40, root / 'previous')
            self.assertEqual(release.manifest(root / 'site'), old)
            self.assertEqual(release.site_manifest(root / 'site')['commit'], 'b' * 40)
            self.assertEqual((root / 'site/server.mjs').read_text(), 'website ' + 'b' * 40)

    def test_site_payload_cannot_replace_the_app(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            self.fixture(root / 'previous')
            self.fixture(root / 'site', tag='v0.2.0')
            self.site_fixture(root / 'site', 'b' * 40)
            with self.assertRaisesRegex(ValueError, 'must not supply'):
                release.stage_site(root / 'site', 'b' * 40, root / 'previous')

    def test_app_update_preserves_newer_published_site(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            self.fixture(root / 'previous')
            self.site_fixture(root / 'previous', 'b' * 40)
            new_app = self.fixture(root / 'app', tag='v0.2.0', commit='c' * 40)
            self.site_fixture(root / 'app', 'c' * 40)
            release.stage_app(root / 'app', 'v0.2.0', 'c' * 40, root / 'previous')
            self.assertEqual(release.manifest(root / 'app'), new_app)
            self.assertEqual(release.site_manifest(root / 'app')['commit'], 'b' * 40)
            self.assertEqual((root / 'app/dist/app.js').read_text(), 'website ' + 'b' * 40)
            self.site_fixture(root / 'next-site', 'd' * 40)
            release.stage_site(root / 'next-site', 'd' * 40, root / 'app')
            self.assertEqual(release.manifest(root / 'next-site'), new_app)
            self.assertEqual(release.site_manifest(root / 'next-site')['commit'], 'd' * 40)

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
