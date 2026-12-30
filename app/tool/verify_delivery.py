"""Validate release manifests and local allowlist mirrors after artifact download."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import sys
import zipfile
import subprocess

from source_fingerprint import EXCLUDED_TRACKED_SOURCES, canonical_bytes
from build_identity import verify_packaged_identity
from verify_release_pair import verify_files


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_manifest(folder, platform, expected_commit=None, expected_run=None,
                    expected_run_attempt=None, *, allow_historical=False):
    manifest_path = folder / 'release-manifest.json'
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    assert manifest['platform'] == platform, (manifest_path, manifest['platform'])
    if expected_commit is not None:
        assert manifest['commit'] == expected_commit, (manifest['commit'], expected_commit)
    if expected_run is not None:
        assert str(manifest['run']) == str(expected_run), (manifest['run'], expected_run)
    verify_files(folder, manifest)
    if not allow_historical or manifest.get('schemaVersion') == 2:
        verify_packaged_identity(
            folder, platform, manifest, commit=expected_commit,
            run=str(expected_run) if expected_run is not None else None,
            run_attempt=expected_run_attempt,
        )
    elif any(key in manifest for key in ('schemaVersion', 'buildIdentity', 'buildInfoSha256', 'runAttempt')):
        raise ValueError('Partial candidate identity cannot be read as a historical manifest')
    return manifest


def verify_apk(path):
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        libs = [name for name in names if name.endswith(('/libapp.so', '/libflutter.so'))]
        assert libs, f'No Flutter native libraries in {path.name}'
        machines = {}
        for name in libs:
            data = archive.read(name)
            assert data[:4] == b'\x7fELF', f'Invalid ELF header: {name}'
            machines[name] = struct.unpack_from('<H', data, 18)[0]
        abi = 'arm64-v8a' if 'arm64' in path.name else 'armeabi-v7a'
        expected_machine = 183 if abi == 'arm64-v8a' else 40
        assert all(value == expected_machine for value in machines.values()), (abi, machines)
        return {'apk': path.name, 'abi': abi, 'sha256': sha256(path), 'elf': machines}


def verify_pe(folder, manifest):
    result = {}
    for relative in manifest['sha256']:
        if not relative.lower().endswith(('.exe', '.dll')):
            continue
        path = folder / Path(relative)
        data = path.read_bytes()
        offset = struct.unpack_from('<I', data, 0x3c)[0]
        assert data[offset:offset + 4] == b'PE\0\0', f'Invalid PE header: {relative}'
        machine = struct.unpack_from('<H', data, offset + 4)[0]
        assert machine == 0x8664, f'Unexpected PE machine {machine:#x}: {relative}'
        result[relative] = machine
    assert result, 'Windows manifest has no EXE or DLL files'
    return result


def compare_file_sets(private_root, public_root, paths, excluded=()):
    private = set()
    public = set()
    for root, target in ((private_root, private), (public_root, public)):
        tracked = subprocess.check_output(
            ['git', '-C', str(root), 'ls-files', '--', *paths],
            text=True, encoding='utf-8',
        ).splitlines()
        target.update(path.replace('\\', '/') for path in tracked)
    public.difference_update(EXCLUDED_TRACKED_SOURCES)
    for pattern in excluded:
        public = {path for path in public if pattern not in path}
    missing = sorted(private - public - EXCLUDED_TRACKED_SOURCES)
    unexpected = sorted(public - private)
    assert not missing and not unexpected, {'missing_public': missing, 'unexpected_public': unexpected}
    mismatches = []
    for relative in sorted(public):
        if canonical_bytes(private_root / relative) != canonical_bytes(public_root / relative):
            mismatches.append(relative)
    return {'private_files': len(private), 'public_files': len(public), 'byte_differences': mismatches}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--android', type=Path)
    parser.add_argument('--windows', type=Path)
    parser.add_argument('--commit')
    parser.add_argument('--run')
    parser.add_argument('--run-attempt')
    parser.add_argument('--allow-historical', action='store_true',
                        help='Read pre-identity archives only. Never use for candidate acceptance.')
    parser.add_argument('--private-root', type=Path)
    parser.add_argument('--public-root', type=Path)
    args = parser.parse_args()
    if (args.android or args.windows) and not args.allow_historical and not all(
        (args.commit, args.run, args.run_attempt)
    ):
        parser.error('--commit, --run and --run-attempt are required for candidate verification')
    report = {}
    if args.android:
        manifest = verify_manifest(
            args.android, 'android', args.commit, args.run, args.run_attempt,
            allow_historical=args.allow_historical,
        )
        apks = [verify_apk(path) for path in sorted(args.android.glob('*.apk'))]
        assert len(apks) == 2 and {item['abi'] for item in apks} == {'armeabi-v7a', 'arm64-v8a'}
        report['android'] = {
            'manifest_files': len(manifest['sha256']), 'apks': apks,
            'buildIdentity': manifest.get('buildIdentity'),
            'buildInfoSha256': manifest.get('buildInfoSha256'),
        }
    if args.windows:
        manifest = verify_manifest(
            args.windows, 'windows', args.commit, args.run, args.run_attempt,
            allow_historical=args.allow_historical,
        )
        report['windows'] = {
            'manifest_files': len(manifest['sha256']), 'pe': verify_pe(args.windows, manifest),
            'buildIdentity': manifest.get('buildIdentity'),
            'buildInfoSha256': manifest.get('buildInfoSha256'),
        }
    if args.private_root and args.public_root:
        report['mirror'] = compare_file_sets(
            args.private_root, args.public_root,
            ['.github/workflows/build.yml', 'app/lib', 'app/test', 'app/tool'],
        )
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
