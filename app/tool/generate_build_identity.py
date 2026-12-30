"""Generate the deterministic CI identity before all tests and builds."""
import argparse
import json
from pathlib import Path
import subprocess

from build_identity import ASSET, create_identity, encode_identity, pubspec_version
from source_fingerprint import source_tree_sha256, text_digest


ROOT = Path(__file__).resolve().parents[1]


def generate(app_root, sdk_file, *, commit, run, run_attempt):
    app_root = Path(app_root)
    head = subprocess.check_output(
        ['git', '-C', str(app_root.parent), 'rev-parse', 'HEAD'],
        text=True, encoding='utf-8',
    ).strip()
    if head != commit:
        raise ValueError('Candidate commit differs from checked out HEAD')
    identity = create_identity(
        app_version=pubspec_version(app_root),
        sdk=json.loads(Path(sdk_file).read_text(encoding='utf-8-sig')),
        commit=commit, run=run, run_attempt=run_attempt,
        lock_sha256=text_digest(app_root / 'pubspec.lock'),
        source_sha256=source_tree_sha256(app_root),
    )
    data = encode_identity(identity)
    (app_root / ASSET).write_bytes(data)
    return identity


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sdk-metadata', required=True, type=Path)
    parser.add_argument('--commit', required=True)
    parser.add_argument('--run', required=True)
    parser.add_argument('--run-attempt', required=True)
    args = parser.parse_args()
    identity = generate(
        ROOT, args.sdk_metadata, commit=args.commit, run=args.run, run_attempt=args.run_attempt,
    )
    print(json.dumps(identity, indent=2))


if __name__ == '__main__':
    main()
