import json
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tool'))
from verify_release_pair import verify


class ReleasePairTests(unittest.TestCase):
    def test_pair_requires_same_identity_and_matching_files(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            manifests = []
            for platform in ('android', 'windows'):
                output = root / platform
                output.mkdir()
                name = 'app-arm64-v8a-release.apk' if platform == 'android' else 'xingyu.exe'
                (output / name).write_bytes(b'artifact')
                import hashlib
                digest = hashlib.sha256(b'artifact').hexdigest()
                manifest = {
                    'platform': platform, 'commit': 'abc123', 'run': '42',
                    'sourceTreeSha256': 'a' * 64, 'pubspecLockSha256': 'b' * 64,
                    'sha256': {name: digest},
                }
                (output / 'release-manifest.json').write_text(json.dumps(manifest))
                manifests.append(output)
            (manifests[0] / 'app-armeabi-v7a-release.apk').write_bytes(b'artifact')
            android_manifest = json.loads((manifests[0] / 'release-manifest.json').read_text())
            android_manifest['sha256']['app-armeabi-v7a-release.apk'] = android_manifest['sha256']['app-arm64-v8a-release.apk']
            (manifests[0] / 'release-manifest.json').write_text(json.dumps(android_manifest))
            self.assertEqual(verify(*manifests, 'abc123', 42)['commit'], 'abc123')
            android_manifest['sourceTreeSha256'] = 'c' * 64
            (manifests[0] / 'release-manifest.json').write_text(json.dumps(android_manifest))
            with self.assertRaisesRegex(ValueError, 'sourceTreeSha256'):
                verify(*manifests, 'abc123', 42)


if __name__ == '__main__':
    unittest.main()
