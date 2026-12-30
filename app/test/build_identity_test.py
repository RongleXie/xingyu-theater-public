import contextlib
import hashlib
import io
import json
import os
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tool'))
from build_identity import (
    ANDROID_APKS, APK_ASSET, ASSET, WINDOWS_ASSET, create_identity,
    decode_identity, encode_identity, identity_sha256, packaged_identity,
)
from generate_build_identity import generate
import release_manifest
from verify_delivery import verify_manifest, verify_pe
from verify_release_pair import verify


COMMIT = 'a' * 40
SDK = {
    'frameworkVersion': '3.50.3', 'frameworkRevision': 'b' * 40,
    'dartSdkVersion': '3.13.0 (stable) (date) on linux_x64',
    'repositoryUrl': 'https://private.invalid/sdk',
    'flutterRoot': 'C:/private/sdk',
}


def identity(**overrides):
    value = create_identity(
        app_version='1.0.0+1', sdk=SDK, commit=COMMIT, run='42', run_attempt='2',
        lock_sha256='c' * 64, source_sha256='d' * 64,
    )
    return value | overrides


def local_identity():
    return {key: value if key in ('schemaVersion', 'appVersion') else
            'local' if key == 'kind' else None for key, value in identity().items()}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def apk(path, data, assets=None):
    abi = 'arm64-v8a' if 'arm64' in path.name else 'armeabi-v7a'
    machine = 183 if abi == 'arm64-v8a' else 40
    header = b'\x7fELF' + b'\x00' * 14 + struct.pack('<H', machine) + b'\x00' * 40
    with ZipFile(path, 'w') as archive:
        for library in ('libapp.so', 'libflutter.so'):
            archive.writestr(f'lib/{abi}/{library}', header)
        if data is not None:
            archive.writestr(APK_ASSET, data)
        for name, content in (assets or {}).items():
            archive.writestr('assets/flutter_assets/' + name, content)


def package(folder, platform, value=None):
    folder.mkdir()
    value = value or identity()
    data = encode_identity(value)
    if platform == 'android':
        for name in ANDROID_APKS:
            apk(folder / name, data)
    else:
        asset = folder / WINDOWS_ASSET
        asset.parent.mkdir(parents=True)
        asset.write_bytes(data)
        header = bytearray(128)
        struct.pack_into('<I', header, 0x3c, 64)
        header[64:68] = b'PE\0\0'
        struct.pack_into('<H', header, 68, 0x8664)
        (folder / 'xingyu.exe').write_bytes(header)
    manifest = {
        'schemaVersion': 2, 'evidenceRole': 'releaseCandidate',
        'platform': platform, 'commit': value['commit'], 'run': value['run'],
        'runAttempt': value['runAttempt'], 'buildIdentity': value,
        'buildInfoSha256': identity_sha256(data),
        'sourceTreeSha256': value['sourceTreeSha256'],
        'pubspecLockSha256': value['pubspecLockSha256'],
        'signingMode': 'debug-internal',
    }
    save_manifest(folder, manifest, rehash=True)
    return manifest


def save_manifest(folder, manifest, rehash=False):
    if rehash:
        manifest['sha256'] = {
            item.relative_to(folder).as_posix(): sha(item) for item in folder.rglob('*')
            if item.is_file() and item.name != 'release-manifest.json'
        }
    (folder / 'release-manifest.json').write_text(json.dumps(manifest), encoding='utf-8')


class BuildIdentityTests(unittest.TestCase):
    def test_encoder_is_deterministic_and_ignores_unrelated_sdk_metadata(self):
        value = identity()
        self.assertEqual(decode_identity(encode_identity(value), require_ci=True), value)
        data = encode_identity(value)
        self.assertTrue(data.endswith(b'\n'))
        self.assertNotIn(b'\r', data)
        self.assertNotIn(b'private', data)
        other_sdk = dict(SDK, dartSdkVersion='3.13.0 (stable) on windows_x64', flutterRoot='other')
        self.assertEqual(value, create_identity(
            app_version='1.0.0+1', sdk=other_sdk, commit=COMMIT, run='42', run_attempt='2',
            lock_sha256='c' * 64, source_sha256='d' * 64,
        ))

    def test_local_is_readable_and_cannot_pass_a_candidate(self):
        self.assertEqual(decode_identity(encode_identity(local_identity()))['kind'], 'local')
        with self.assertRaisesRegex(ValueError, 'CI'):
            decode_identity(encode_identity(local_identity()), require_ci=True)
        for key in ('commit', 'run', 'runAttempt', 'sourceTreeSha256'):
            with self.subTest(key=key), self.assertRaises(ValueError):
                encode_identity(local_identity() | {key: identity()[key]})

    def test_strict_schema_rejects_missing_extra_and_unsafe_fields(self):
        for field in identity():
            value = identity()
            value.pop(field)
            with self.subTest(missing=field), self.assertRaises(ValueError):
                decode_identity(json.dumps(value).encode())
        for field, value in {
            'schemaVersion': True, 'commit': 'short', 'run': '01', 'runAttempt': 2,
            'flutterVersion': 'https://private.invalid/video',
            'frameworkRevision': 'C:/private/path', 'dartVersion': 'title',
            'appVersion': '100/series', 'sourceTreeSha256': 'Authorization: secret',
            'url': 'https://private.invalid/secret',
        }.items():
            with self.subTest(field=field), self.assertRaises(ValueError):
                decode_identity(json.dumps(identity(**{field: value})).encode())
        for data in (b'{}', b'{', b'\xff', b'x' * 8193,
                     encode_identity(identity()).replace(b'"kind": "ci"', b'"kind": "ci", "kind": "ci"')):
            with self.assertRaises(ValueError):
                decode_identity(data)

    def test_generator_checks_head_and_writes_canonical_bytes_without_self_reference(self):
        with tempfile.TemporaryDirectory() as temp:
            app = Path(temp) / 'app'
            (app / 'assets').mkdir(parents=True)
            (app / 'pubspec.yaml').write_text('version: 1.0.0+1\n', encoding='utf-8')
            (app / 'pubspec.lock').write_bytes(b'packages:\r\n')
            metadata = app / 'sdk.json'
            metadata.write_text(json.dumps(SDK), encoding='utf-8')
            with patch('generate_build_identity.subprocess.check_output', return_value=COMMIT + '\n'), \
                    patch('generate_build_identity.source_tree_sha256', return_value='d' * 64) as source:
                first = generate(app, metadata, commit=COMMIT, run='42', run_attempt='2')
                data = (app / ASSET).read_bytes()
                second = generate(app, metadata, commit=COMMIT, run='42', run_attempt='2')
                self.assertEqual(first, second)
                self.assertEqual(data, (app / ASSET).read_bytes())
                self.assertEqual(source.call_args.args, (app,))
                self.assertEqual(first['pubspecLockSha256'], hashlib.sha256(b'packages:\n').hexdigest())
            with patch('generate_build_identity.subprocess.check_output', return_value='e' * 40):
                with self.assertRaisesRegex(ValueError, 'HEAD'):
                    generate(app, metadata, commit=COMMIT, run='42', run_attempt='2')


class CandidatePackageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.android = self.root / 'android'
        self.windows = self.root / 'windows'
        self.android_manifest = package(self.android, 'android')
        self.windows_manifest = package(self.windows, 'windows')

    def verify(self, **kwargs):
        return verify(self.android, self.windows, COMMIT, '42', run_attempt='2', **kwargs)

    def test_pair_and_delivery_reopen_all_three_actual_packages(self):
        report = self.verify()
        self.assertEqual(report['buildIdentity'], identity())
        self.assertEqual(report['runAttempt'], '2')
        self.assertEqual(report['evidenceRole'], 'releaseCandidate')
        self.assertEqual(report['androidFiles'], 2)
        self.assertEqual(report['windowsFiles'], 2)
        for folder, platform in ((self.android, 'android'), (self.windows, 'windows')):
            manifest = verify_manifest(folder, platform, COMMIT, '42', '2')
            self.assertEqual(manifest['buildIdentity'], identity())
        self.assertEqual(verify_pe(self.windows, self.windows_manifest)['xingyu.exe'], 0x8664)

    def test_wrong_candidate_commit_run_or_attempt_is_rejected_by_both_verifiers(self):
        for commit, run, attempt in [('e' * 40, '42', '2'), (COMMIT, '43', '2'),
                                     (COMMIT, '42', '3'), (COMMIT, '42', None)]:
            with self.subTest(commit=commit, run=run, attempt=attempt):
                with self.assertRaises(ValueError):
                    verify(self.android, self.windows, commit, run, run_attempt=attempt)
                with self.assertRaises((ValueError, AssertionError)):
                    verify_manifest(self.windows, 'windows', commit, run, attempt)

    def test_rehashing_a_tampered_apk_does_not_bypass_identity_validation(self):
        for value in (identity(runAttempt='3'), local_identity()):
            apk(self.android / ANDROID_APKS[0], encode_identity(value))
            save_manifest(self.android, self.android_manifest, rehash=True)
            with self.assertRaises(ValueError):
                self.verify()
            with self.assertRaises(ValueError):
                verify_manifest(self.android, 'android', COMMIT, '42', '2')

    def test_two_architectures_must_contain_identical_identity_bytes(self):
        apk(self.android / ANDROID_APKS[0], encode_identity(identity()) + b' ')
        save_manifest(self.android, self.android_manifest, rehash=True)
        with self.assertRaisesRegex(ValueError, 'bytes differ'):
            self.verify()

    def test_windows_asset_tampering_survives_rehash_but_fails_identity_check(self):
        for data in (b'{}', encode_identity(identity(commit='e' * 40)),
                     encode_identity(identity()).replace(b'\n', b'\r\n')):
            (self.windows / WINDOWS_ASSET).write_bytes(data)
            save_manifest(self.windows, self.windows_manifest, rehash=True)
            with self.assertRaises(ValueError):
                self.verify()
            with self.assertRaises(ValueError):
                verify_manifest(self.windows, 'windows', COMMIT, '42', '2')

    def test_missing_and_malformed_identity_cannot_be_historical_fallback(self):
        for key in ('buildIdentity', 'buildInfoSha256', 'runAttempt', 'schemaVersion'):
            value = dict(self.windows_manifest)
            value.pop(key)
            save_manifest(self.windows, value)
            for historical in (False, True):
                with self.subTest(key=key, historical=historical), self.assertRaises(ValueError):
                    self.verify(allow_historical=historical)
        save_manifest(self.windows, self.windows_manifest)
        (self.windows / WINDOWS_ASSET).unlink()
        save_manifest(self.windows, self.windows_manifest, rehash=True)
        with self.assertRaisesRegex(ValueError, 'missing'):
            self.verify()

    def test_pre_identity_archives_require_explicit_historical_mode(self):
        for folder, original in ((self.android, self.android_manifest), (self.windows, self.windows_manifest)):
            manifest = {key: value for key, value in original.items() if key not in {
                'schemaVersion', 'evidenceRole', 'buildIdentity', 'buildInfoSha256', 'runAttempt',
            }}
            save_manifest(folder, manifest)
        with self.assertRaises(ValueError):
            self.verify()
        report = self.verify(allow_historical=True)
        self.assertEqual(report['evidenceRole'], 'historical')
        with self.assertRaises(ValueError):
            verify_manifest(self.windows, 'windows', COMMIT, '42', '2')
        self.assertEqual(verify_manifest(
            self.windows, 'windows', COMMIT, '42', allow_historical=True,
        )['platform'], 'windows')

    def test_manifest_top_level_and_identity_digest_cannot_disagree(self):
        for key in ('commit', 'run', 'runAttempt', 'pubspecLockSha256',
                    'sourceTreeSha256', 'buildInfoSha256'):
            manifest = dict(self.windows_manifest)
            manifest[key] = 'f' * 64
            save_manifest(self.windows, manifest)
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.verify()


class ManifestGenerationTests(unittest.TestCase):
    def test_actual_assets_are_checked_and_new_identity_is_recorded(self):
        with tempfile.TemporaryDirectory() as temp:
            app = Path(temp)
            assets = {
                'remote_web/index.html': b'<html>fixture</html>\r\n',
                'assets/catalog.json': b'{}\r\n',
                'assets/media/demo.mp4': b'fixture media',
                'assets/posters/demo.jpg': b'fixture poster',
            }
            for relative, data in assets.items():
                target = app / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
            (app / 'pubspec.yaml').write_text('version: 1.0.0+1\n', encoding='utf-8')
            (app / 'pubspec.lock').write_bytes(b'lock\r\n')
            (app / 'build').mkdir()
            (app / 'build/flutter-version.json').write_text(json.dumps(SDK), encoding='utf-8')
            value = identity(pubspecLockSha256=hashlib.sha256(b'lock\n').hexdigest())
            data = encode_identity(value)
            (app / ASSET).write_bytes(data)
            folder = app / 'build/app/outputs/flutter-apk'
            folder.mkdir(parents=True)
            for name in ANDROID_APKS:
                apk(folder / name, data, assets)
            with patch.object(release_manifest, 'ROOT', app), \
                    patch.object(release_manifest, 'source_tree_sha256', return_value='d' * 64), \
                    patch.dict(os.environ, {'GITHUB_SHA': COMMIT, 'GITHUB_RUN_ID': '42', 'GITHUB_RUN_ATTEMPT': '2'}), \
                    contextlib.redirect_stdout(io.StringIO()):
                result = release_manifest.generate('android')
                self.assertEqual(result['buildIdentity'], value)
                self.assertEqual(result['buildInfoSha256'], identity_sha256(data))
                self.assertEqual(result['runAttempt'], '2')
                self.assertEqual(packaged_identity(folder, 'android'), data)
                changed = dict(assets, **{'assets/catalog.json': b'{}\n'})
                apk(folder / ANDROID_APKS[0], data, changed)
                with self.assertRaisesRegex(ValueError, 'asset differs'):
                    release_manifest.generate('android')


if __name__ == '__main__':
    unittest.main()
