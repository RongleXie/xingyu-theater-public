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
    process = subprocess.Popen(
        ['git', '-C', str(repository), 'cat-file', '--batch'],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE,
    )
    assert process.stdin is not None and process.stdout is not None
    for relative in sorted(paths):
        name = relative.replace('\\', '/').encode('utf-8')
        # Use the commit blob instead of checkout bytes. This makes the
        # fingerprint identical on Linux and Windows even when checkout
        # settings choose different line endings.
        process.stdin.write(f'HEAD:{relative}\n'.encode('utf-8'))
        process.stdin.flush()
        header = process.stdout.readline().split()
        if len(header) < 3 or header[1] == b'dead':
            process.kill()
            raise FileNotFoundError(f'Tracked build input is missing: {relative}')
        size = int(header[2])
        data = process.stdout.read(size)
        process.stdout.read(1)
        digest.update(len(name).to_bytes(8, 'big'))
        digest.update(name)
        digest.update(len(data).to_bytes(8, 'big'))
        digest.update(data)
    if not paths:
        raise RuntimeError('No tracked app or workflow sources were fingerprinted')
    process.stdin.close()
    if process.wait() != 0:
        raise RuntimeError('git cat-file failed while fingerprinting sources')
    return digest.hexdigest()
