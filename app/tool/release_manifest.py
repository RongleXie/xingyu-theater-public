"""Check packaged demo assets against the source tree and inventory each release."""
import hashlib
import json
import os
from pathlib import Path
import sys
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            result.update(block)
    return result.hexdigest()


def check_assets(read):
    for path in [ROOT / 'remote_web/index.html', ROOT / 'assets/catalog.json',
                 *sorted((ROOT / 'assets/media').glob('*.mp4')),
                 *sorted((ROOT / 'assets/posters').glob('*.jpg'))]:
        name = path.relative_to(ROOT).as_posix()
        if read(name) != path.read_bytes():
            raise ValueError(f'Packaged asset differs from source: {name}')


def generate(platform):
    if platform == 'android':
        folder = ROOT / 'build/app/outputs/flutter-apk'
        files = [folder / f'app-{abi}-release.apk' for abi in ('armeabi-v7a', 'arm64-v8a')]
        for path in files:
            with ZipFile(path) as apk:
                check_assets(lambda name: apk.read('assets/flutter_assets/' + name))
    elif platform == 'windows':
        folder = ROOT / 'build/windows/x64/runner/Release'
        check_assets(lambda name: (folder / 'data/flutter_assets' / name).read_bytes())
        files = sorted(p for p in folder.rglob('*') if p.is_file() and p != folder / 'release-manifest.json')
    else:
        raise ValueError(platform)
    manifest = {
        'platform': platform,
        'commit': os.environ.get('GITHUB_SHA'),
        'run': os.environ.get('GITHUB_RUN_ID'),
        'pubspecLockSha256': digest(ROOT / 'pubspec.lock'),
        'sha256': {p.relative_to(folder).as_posix(): digest(p) for p in files},
    }
    report = json.dumps(manifest, indent=2)
    (folder / 'release-manifest.json').write_text(report, encoding='utf-8')
    print(report)


if __name__ == '__main__':
    generate(sys.argv[1])
