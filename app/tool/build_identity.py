"""Strict shared contract for generated and packaged candidate identities."""
import hashlib
import json
from pathlib import Path
import re
from zipfile import ZipFile


ASSET = 'assets/build-info.json'
APK_ASSET = 'assets/flutter_assets/' + ASSET
WINDOWS_ASSET = 'data/flutter_assets/' + ASSET
ANDROID_APKS = ('app-armeabi-v7a-release.apk', 'app-arm64-v8a-release.apk')
FIELDS = (
    'schemaVersion', 'kind', 'appVersion', 'commit', 'run', 'runAttempt',
    'flutterVersion', 'frameworkRevision', 'dartVersion',
    'pubspecLockSha256', 'sourceTreeSha256',
)
VERSION = r'[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?(?:\+[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?'
PATTERNS = {
    'appVersion': r'[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+',
    'commit': r'[0-9a-f]{40}',
    'run': r'[1-9][0-9]{0,19}',
    'runAttempt': r'[1-9][0-9]{0,19}',
    'flutterVersion': VERSION,
    'frameworkRevision': r'[0-9a-f]{40}',
    'dartVersion': VERSION,
    'pubspecLockSha256': r'[0-9a-f]{64}',
    'sourceTreeSha256': r'[0-9a-f]{64}',
}


def unique_fields(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError('Duplicate build identity field')
        result[key] = value
    return result


def validate_identity(value, *, require_ci=False):
    if not isinstance(value, dict) or set(value) != set(FIELDS):
        raise ValueError('Build identity fields are missing or unexpected')
    if type(value['schemaVersion']) is not int or value['schemaVersion'] != 1:
        raise ValueError('Unsupported build identity schemaVersion')
    if value['kind'] not in ('ci', 'local'):
        raise ValueError('Unknown build identity kind')
    if require_ci and value['kind'] != 'ci':
        raise ValueError('Candidate requires a CI build identity')
    for key, pattern in PATTERNS.items():
        item = value[key]
        if value['kind'] == 'local' and key != 'appVersion':
            if item is not None:
                raise ValueError('Local build identity contains candidate metadata')
        elif not isinstance(item, str) or len(item) > 128 or not re.fullmatch(pattern, item):
            raise ValueError(f'Invalid build identity {key}')
    return {key: value[key] for key in FIELDS}


def decode_identity(data, *, require_ci=False):
    if len(data) > 8192:
        raise ValueError('Build identity exceeds the size limit')
    try:
        value = json.loads(data.decode('utf-8'), object_pairs_hook=unique_fields)
    except (UnicodeError, json.JSONDecodeError) as error:
        raise ValueError('Build identity is not valid UTF-8 JSON') from error
    return validate_identity(value, require_ci=require_ci)


def encode_identity(value):
    value = validate_identity(value)
    return (json.dumps(value, ensure_ascii=True, indent=2) + '\n').encode('utf-8')


def identity_sha256(data):
    return hashlib.sha256(data).hexdigest()


def pubspec_version(app_root):
    text = (Path(app_root) / 'pubspec.yaml').read_text(encoding='utf-8')
    matches = re.findall(r'^version: ([^\r\n]+)$', text, re.MULTILINE)
    if len(matches) != 1 or not re.fullmatch(PATTERNS['appVersion'], matches[0]):
        raise ValueError('pubspec must contain one numeric application version and build number')
    return matches[0]


def create_identity(*, app_version, sdk, commit, run, run_attempt, lock_sha256, source_sha256):
    # SDK machine output contains unrelated paths and repository URLs. Only
    # these three fields cross the identity boundary.
    dart_version = sdk.get('dartSdkVersion')
    if not isinstance(dart_version, str) or not dart_version.split():
        raise ValueError('SDK machine metadata has no Dart version')
    return validate_identity({
        'schemaVersion': 1,
        'kind': 'ci',
        'appVersion': app_version,
        'commit': commit,
        'run': run,
        'runAttempt': run_attempt,
        'flutterVersion': sdk.get('frameworkVersion'),
        'frameworkRevision': sdk.get('frameworkRevision'),
        'dartVersion': dart_version.split()[0],
        'pubspecLockSha256': lock_sha256,
        'sourceTreeSha256': source_sha256,
    }, require_ci=True)


def require_candidate(value, *, commit, run, run_attempt):
    value = validate_identity(value, require_ci=True)
    for key, expected in (('commit', commit), ('run', run), ('runAttempt', run_attempt)):
        if expected is None or not isinstance(expected, str) or not re.fullmatch(PATTERNS[key], expected):
            raise ValueError(f'Candidate requires a valid expected {key}')
        if value[key] != expected:
            raise ValueError(f'Packaged build identity {key} does not match candidate')
    return value


def packaged_identity(folder, platform):
    folder = Path(folder)
    if platform == 'android':
        if {path.name for path in folder.glob('*.apk')} != set(ANDROID_APKS):
            raise ValueError('Expected exactly the ARMv7 and ARM64 release APKs')
        data = None
        for name in ANDROID_APKS:
            with ZipFile(folder / name) as archive:
                if archive.namelist().count(APK_ASSET) != 1:
                    raise ValueError('APK build identity asset is missing or duplicated')
                current = archive.read(APK_ASSET)
            decode_identity(current, require_ci=True)
            if data is not None and current != data:
                raise ValueError('Android architecture build identity bytes differ')
            data = current
        return data
    if platform == 'windows':
        try:
            data = (folder / WINDOWS_ASSET).read_bytes()
        except FileNotFoundError as error:
            raise ValueError('Windows build identity asset is missing') from error
        decode_identity(data, require_ci=True)
        return data
    raise ValueError('Unknown package platform')


def verify_packaged_identity(folder, platform, manifest, *, commit, run, run_attempt):
    if manifest.get('schemaVersion') != 2 or manifest.get('evidenceRole') != 'releaseCandidate':
        raise ValueError('Candidate requires a version 2 releaseCandidate manifest')
    declared = require_candidate(
        manifest.get('buildIdentity'), commit=commit, run=run, run_attempt=run_attempt,
    )
    for key in ('commit', 'run', 'runAttempt', 'pubspecLockSha256', 'sourceTreeSha256'):
        if manifest.get(key) != declared[key]:
            raise ValueError(f'Manifest {key} differs from build identity')
    data = packaged_identity(folder, platform)
    actual = decode_identity(data, require_ci=True)
    if actual != declared:
        raise ValueError('Packaged build identity differs from manifest')
    if identity_sha256(data) != manifest.get('buildInfoSha256'):
        raise ValueError('Packaged buildInfoSha256 differs from manifest')
    # Generated bytes are canonical, including their final LF. Reformatting
    # only this asset still invalidates the candidate.
    if data != encode_identity(declared):
        raise ValueError('Packaged build identity bytes are not canonical')
    if platform == 'windows' and WINDOWS_ASSET not in manifest.get('sha256', {}):
        raise ValueError('Windows inventory does not cover the build identity asset')
    if platform == 'android' and not set(ANDROID_APKS).issubset(manifest.get('sha256', {})):
        raise ValueError('Android inventory does not cover both APKs')
    return actual
