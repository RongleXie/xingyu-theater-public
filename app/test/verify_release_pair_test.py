import hashlib
import json
import tempfile
import unittest
from pathlib import Path
import sys
import zipfile
import struct

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tool'))
from verify_release_pair import verify


def write_apk(path, abi):
    machine = 183 if abi == 'arm64-v8a' else 40
    header = b'\x7fELF' + b'\x00' * 14 + struct.pack('<H', machine)
    with zipfile.ZipFile(path, 'w') as archive:
        for library in ('libapp.so', 'libflutter.so'):
            archive.writestr(f'lib/{abi}/{library}', header + b'\x00' * 40)


class ReleasePairTests(unittest.TestCase):
    def test_pair_requires_same_identity_hashes_and_android_abis(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            android = root / 'android'
            windows = root / 'windows'
            android.mkdir()
            windows.mkdir()
            write_apk(android / 'app-arm64-v8a-release.apk', 'arm64-v8a')
            write_apk(android / 'app-armeabi-v7a-release.apk', 'armeabi-v7a')
            (windows / 'xingyu.exe').write_bytes(b'artifact')

            manifests = []
            for platform, folder, names in (
                ('android', android, ['app-arm64-v8a-release.apk', 'app-armeabi-v7a-release.apk']),
                ('windows', windows, ['xingyu.exe']),
            ):
                manifest = {
                    'platform': platform, 'commit': 'abc123', 'run': '42',
                    'sourceTreeSha256': 'a' * 64, 'pubspecLockSha256': 'b' * 64,
                    'signingMode': 'debug-internal',
                    'sha256': {name: hashlib.sha256((folder / name).read_bytes()).hexdigest() for name in names},
                }
                (folder / 'release-manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
                manifests.append(folder)

            report = verify(android, windows, 'abc123', 42, allow_historical=True)
            self.assertEqual(report['androidFiles'], 2)
            self.assertEqual(set(report['androidElf']), {'app-arm64-v8a-release.apk', 'app-armeabi-v7a-release.apk'})
            manifest = json.loads((android / 'release-manifest.json').read_text(encoding='utf-8'))
            manifest['sourceTreeSha256'] = 'c' * 64
            (android / 'release-manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'sourceTreeSha256'):
                verify(android, windows, 'abc123', 42, allow_historical=True)

            manifest = json.loads((android / 'release-manifest.json').read_text(encoding='utf-8'))
            manifest['sourceTreeSha256'] = 'a' * 64
            manifest['signingMode'] = 'release'
            (android / 'release-manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'signingMode'):
                verify(android, windows, 'abc123', 42, require_release=True, allow_historical=True)


if __name__ == '__main__':
    unittest.main()
