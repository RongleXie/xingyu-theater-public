"""Fingerprint tracked app sources independently of checkout line endings."""
import hashlib
from pathlib import Path
import subprocess

EXCLUDED_TRACKED_SOURCES = {'app/tool/render_local_test.dart'}

TEXT_SUFFIXES = {
    '.dart', '.py', '.json', '.yaml', '.yml', '.md', '.txt', '.xml',
    '.gradle', '.kts', '.kt', '.properties', '.html', '.js', '.css',
    '.sh', '.bat', '.ps1', '.frag', '.podspec', '.plist', '.entitlements',
    '.lock', '.cpp', '.cc', '.cmake', '.gitignore', '.metadata',
    '.manifest', '.mjs', '.rc',
}


def canonical_bytes(path):
    data = path.read_bytes()
    if path.suffix.lower() not in TEXT_SUFFIXES:
        return data
    return data.replace(b'\r\n', b'\n')


def text_digest(path):
    return hashlib.sha256(canonical_bytes(path)).hexdigest()


def source_tree_sha256(app_root):
    repository = Path(app_root).resolve().parent
    paths = subprocess.check_output(
        ['git', '-C', str(repository), 'ls-files', '--', 'app', '.github/workflows/build.yml'],
        text=True, encoding='utf-8',
    ).splitlines()
    paths = [path for path in paths if path.replace('\\', '/') not in EXCLUDED_TRACKED_SOURCES]
    digest = hashlib.sha256()
    for relative in sorted(paths):
        path = repository / relative
        if not path.is_file():
            raise FileNotFoundError(f'Tracked build input is missing: {relative}')
        name = relative.replace('\\', '/').encode('utf-8')
        data = canonical_bytes(path)
        digest.update(len(name).to_bytes(8, 'big'))
        digest.update(name)
        digest.update(len(data).to_bytes(8, 'big'))
        digest.update(data)
    if not paths:
        raise RuntimeError('No tracked app or workflow sources were fingerprinted')
    return digest.hexdigest()
