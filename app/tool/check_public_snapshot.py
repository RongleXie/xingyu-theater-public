"""Reject private development files in a public snapshot checkout."""
import argparse
import json
from pathlib import Path
import subprocess

FORBIDDEN_COMPONENTS = {
    '.trellis', '.codex', '.agents', '.toolchain', 'dist', 'reports', 'report',
    'artifacts', '__pycache__', '.dart_tool', 'node_modules',
}
FORBIDDEN_NAMES = {'local.properties', 'key.properties'}
FORBIDDEN_SUFFIXES = {'.jks', '.keystore', '.p12', '.pfx', '.pem', '.pyc'}


def tracked_paths(root):
    raw = subprocess.check_output(['git', '-C', str(root), 'ls-files', '-z'])
    return [Path(path.decode('utf-8').replace('\\', '/')) for path in raw.split(b'\0') if path]


def scan(paths):
    violations = []
    for path in paths:
        parts = {part.lower() for part in path.parts}
        name = path.name.lower()
        if parts & FORBIDDEN_COMPONENTS:
            violations.append(path.as_posix())
        elif name in FORBIDDEN_NAMES or path.suffix.lower() in FORBIDDEN_SUFFIXES:
            violations.append(path.as_posix())
        elif name.startswith('.env'):
            violations.append(path.as_posix())
    return sorted(set(violations))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--public-root', required=True, type=Path)
    args = parser.parse_args()
    root = args.public_root.resolve()
    paths = tracked_paths(root)
    violations = scan(paths)
    if violations:
        raise SystemExit('Public snapshot contains private/local files: ' + json.dumps(violations))
    if any(path.startswith('.trellis/') or path.startswith('.codex/') for path in (p.as_posix() for p in paths)):
        raise SystemExit('Public snapshot contains project-agent metadata')
    print(f'Public snapshot allowlist check passed for {len(paths)} tracked files at {root}.')


if __name__ == '__main__':
    main()
