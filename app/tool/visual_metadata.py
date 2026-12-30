"""Record the tools, fonts and images used by the visual golden checks."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
from source_fingerprint import source_tree_sha256, text_digest
from verify_visual_goldens import SIZES, STATES, SUITES


ROOT = Path(__file__).resolve().parents[1]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def collect():
    flutter_executable = shutil.which('flutter')
    if flutter_executable is None:
        raise RuntimeError('Flutter is required to record the visual environment')
    flutter_root = Path(flutter_executable).resolve().parent.parent
    flutter = json.loads(subprocess.check_output(
        [flutter_executable, '--version', '--machine'], text=True,
    ))
    fonts = {
        'NotoSansSC': ROOT / 'assets/fonts/NotoSansSC.ttf',
        'MaShanZheng': ROOT / 'assets/fonts/MaShanZheng.ttf',
        'MaterialIcons': flutter_root / 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }
    return {
        'schemaVersion': 1,
        'recordedAtUtc': datetime.now(timezone.utc).isoformat(),
        'commit': os.environ.get('GITHUB_SHA'),
        'repository': os.environ.get('GITHUB_REPOSITORY'),
        'workflow': os.environ.get('GITHUB_WORKFLOW'),
        'workflowRef': os.environ.get('GITHUB_WORKFLOW_REF'),
        'run': os.environ.get('GITHUB_RUN_ID'),
        'runAttempt': os.environ.get('GITHUB_RUN_ATTEMPT'),
        'mode': 'generate' if os.environ.get('UPDATE_GOLDENS') == 'true' else 'compare',
        'runner': {
            'os': os.environ.get('RUNNER_OS', platform.system()),
            'image': os.environ.get('ImageOS'),
            'imageVersion': os.environ.get('ImageVersion'),
            'architecture': platform.machine(),
            'platform': platform.platform(),
        },
        'tools': {'flutter': flutter, 'python': sys.version},
        'viewports': [
            {'width': width, 'height': height} for width, height in SIZES
        ],
        'goldenMatrix': {
            'expectedImageCount': len(STATES) * len(SIZES),
            'suites': [
                {
                    'test': test, 'states': list(states),
                    'expectedImageCount': len(states) * len(SIZES),
                }
                for test, states in SUITES.items()
            ],
        },
        'devicePixelRatio': 1,
        'textScaleFactor': 1,
        'fontSha256': {name: digest(path) for name, path in fonts.items()},
        'pubspecLockSha256': text_digest(ROOT / 'pubspec.lock'),
        'sourceTreeSha256': source_tree_sha256(ROOT),
        'baselineSha256': {
            path.relative_to(ROOT).as_posix(): digest(path)
            for path in sorted((ROOT / 'test/goldens').rglob('*.png'))
        },
        'checks': {
            'formatting': os.environ.get('FORMATTING_OUTCOME'),
            'analyze': os.environ.get('ANALYZE_OUTCOME'),
            'generation': os.environ.get('GOLDEN_GENERATION_OUTCOME'),
            'offline': os.environ.get('OFFLINE_TEST_OUTCOME'),
            'repeat': os.environ.get('GOLDEN_REPEAT_OUTCOME'),
        },
    }


if __name__ == '__main__':
    metadata = collect()
    output = ROOT / 'build/visual/metadata.json'
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
    print(output.relative_to(ROOT).as_posix())
