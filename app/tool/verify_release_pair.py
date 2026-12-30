"""Verify Android and Windows release artifacts came from one identical source tree."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import zipfile

from build_identity import verify_packaged_identity


def verify_files(root, manifest):
    expected = manifest.get('sha256')
    if not isinstance(expected, dict) or not expected:
        raise ValueError('Manifest has no file hashes')
    missing = []
    mismatched = []
    for relative, value in expected.items():
        path = root / Path(relative)
        if not path.is_file():
            missing.append(relative)
            continue
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        if actual != value:
            mismatched.append(relative)
    if missing or mismatched:
        raise ValueError(f'Artifact files missing={missing}, hash_mismatches={mismatched}')
    return len(expected)


def verify_android_abis(apks):
    results = {}
    for apk in apks:
        abi = 'arm64-v8a' if 'arm64' in apk.name else 'armeabi-v7a'
        expected = 183 if abi == 'arm64-v8a' else 40
        with zipfile.ZipFile(apk) as archive:
            libraries = [
                name for name in archive.namelist()
                if name.endswith(('/libapp.so', '/libflutter.so'))
                and name.startswith(f'lib/{abi}/')
            ]
            if not libraries:
                raise ValueError(f'{apk.name} is missing Flutter libraries for {abi}')
            machines = {}
            for name in libraries:
                header = archive.read(name)
                if header[:4] != b'\x7fELF':
                    raise ValueError(f'{apk.name} contains a non-ELF library: {name}')
                machines[name] = struct.unpack_from('<H', header, 18)[0]
            if any(machine != expected for machine in machines.values()):
                raise ValueError(f'{apk.name} has an unexpected ABI: {machines}')
            results[apk.name] = machines
    if len(results) != 2:
        raise ValueError(f'Expected two distinct split APKs, found {sorted(results)}')
    if not any('arm64-v8a' in name for name in results):
        raise ValueError('arm64-v8a split APK is missing')
    if not any('armeabi-v7a' in name for name in results):
        raise ValueError('armeabi-v7a split APK is missing')
    return results


def read_manifest(root, platform, commit, run, *, run_attempt=None, allow_historical=False):
    path = root / 'release-manifest.json'
    manifest = json.loads(path.read_text(encoding='utf-8'))
    for key, value in (('platform', platform), ('commit', commit), ('run', str(run))):
        actual = str(manifest.get(key))
        if actual != str(value):
            raise ValueError(f'{platform} manifest {key}={actual!r}, expected {value!r}')
    fingerprint = manifest.get('sourceTreeSha256')
    if not isinstance(fingerprint, str) or not re.fullmatch(r'[0-9a-f]{64}', fingerprint):
        raise ValueError(f'{platform} sourceTreeSha256 is missing or malformed')
    lock = manifest.get('pubspecLockSha256')
    if not isinstance(lock, str) or not re.fullmatch(r'[0-9a-f]{64}', lock):
        raise ValueError(f'{platform} pubspecLockSha256 is missing or malformed')
    count = verify_files(root, manifest)
    if not allow_historical or manifest.get('schemaVersion') == 2:
        verify_packaged_identity(
            root, platform, manifest, commit=commit, run=str(run), run_attempt=run_attempt,
        )
    elif any(key in manifest for key in ('schemaVersion', 'buildIdentity', 'buildInfoSha256', 'runAttempt')):
        raise ValueError('Partial candidate identity cannot be read as a historical manifest')
    return manifest, count


def verify(android_root, windows_root, commit, run, require_release=False, *, run_attempt=None, allow_historical=False):
    android, android_count = read_manifest(
        android_root, 'android', commit, run, run_attempt=run_attempt, allow_historical=allow_historical,
    )
    windows, windows_count = read_manifest(
        windows_root, 'windows', commit, run, run_attempt=run_attempt, allow_historical=allow_historical,
    )
    for key in ('sourceTreeSha256', 'pubspecLockSha256'):
        if android[key] != windows[key]:
            raise ValueError(f'Android and Windows {key} differ')
    if android.get('signingMode') != windows.get('signingMode'):
        raise ValueError('Android and Windows signingMode differ')
    if require_release and android.get('signingMode') != 'release':
        raise ValueError('release signing was required but manifest is not release')
    if android.get('schemaVersion') != windows.get('schemaVersion'):
        raise ValueError('Historical and candidate manifests cannot be paired')
    if android.get('schemaVersion') == 2:
        for key in ('runAttempt', 'buildIdentity', 'buildInfoSha256'):
            if android[key] != windows[key]:
                raise ValueError(f'Android and Windows {key} differ')
    apks = sorted(android_root.glob('*.apk'))
    report = {
        'commit': commit,
        'run': str(run),
        'runAttempt': android.get('runAttempt'),
        'evidenceRole': android.get('evidenceRole', 'historical'),
        'buildIdentity': android.get('buildIdentity'),
        'buildInfoSha256': android.get('buildInfoSha256'),
        'sourceTreeSha256': android['sourceTreeSha256'],
        'pubspecLockSha256': android['pubspecLockSha256'],
        'androidFiles': android_count,
        'androidApks': [p.name for p in apks],
        'androidElf': verify_android_abis(apks),
        'windowsFiles': windows_count,
    }
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--android', required=True, type=Path)
    parser.add_argument('--windows', required=True, type=Path)
    parser.add_argument('--commit', required=True)
    parser.add_argument('--run', required=True)
    parser.add_argument('--run-attempt')
    parser.add_argument('--allow-historical', action='store_true',
                        help='Read pre-identity archives only. Never use for candidate acceptance.')
    parser.add_argument('--require-release', action='store_true')
    args = parser.parse_args()
    if not args.allow_historical and not args.run_attempt:
        parser.error('--run-attempt is required for candidate verification')
    print(json.dumps(verify(
        args.android,
        args.windows,
        args.commit,
        args.run,
        require_release=args.require_release,
        run_attempt=args.run_attempt,
        allow_historical=args.allow_historical,
    ), indent=2))


if __name__ == '__main__':
    main()
